// GET /api/pushup-streak -> { ok:true, days:["YYYY-MM-DD", ...] }
//
// Elenco dei giorni in cui hai fatto almeno una flessione: unisce i giorni
// salvati dal sito (workouts) e quelli arrivati dal watch Garmin
// (watch_reps / watch_workouts). Il widget delle streak legge questa lista e
// calcola da solo la streak con la data del telefono.

const { getSql, json, ensureWatchTables } = require('./db');

function dayStr(v) {
  return v instanceof Date ? v.toISOString().slice(0, 10) : String(v).slice(0, 10);
}

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET,OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') {
    res.statusCode = 204;
    return res.end();
  }
  if (req.method !== 'GET') {
    res.setHeader('Allow', 'GET,OPTIONS');
    return json(res, 405, { error: 'Metodo non supportato.' });
  }

  let sql;
  try {
    sql = getSql();
  } catch (e) {
    return json(res, 500, { error: 'DATABASE_URL non configurata.' });
  }

  try {
    const days = new Set();
    const rows = await sql`
      SELECT workout_date AS day FROM workouts
      WHERE COALESCE(jsonb_array_length(wide), 0)
          + COALESCE(jsonb_array_length("close"), 0)
          + COALESCE(jsonb_array_length(diamond), 0) > 0
        AND workout_date >= DATE '2020-01-01'
    `;
    rows.forEach((r) => days.add(dayStr(r.day)));

    // Le tabelle del watch possono mancare se non le ha ancora create /api/watch.
    try {
      await ensureWatchTables(sql);
      const w = await sql`SELECT day FROM watch_reps WHERE reps > 0 AND day >= DATE '2020-01-01'`;
      w.forEach((r) => days.add(dayStr(r.day)));
      const ww = await sql`SELECT day FROM watch_workouts WHERE reps > 0 AND day >= DATE '2020-01-01'`;
      ww.forEach((r) => days.add(dayStr(r.day)));
    } catch (e) {
      console.error('[api/pushup-streak] watch', e);
    }

    const list = Array.from(days)
      .filter((d) => /^\d{4}-\d{2}-\d{2}$/.test(d))
      .sort();
    return json(res, 200, { ok: true, days: list });
  } catch (e) {
    console.error('[api/pushup-streak]', e);
    return json(res, 500, { error: 'Errore database: ' + String((e && e.message) || e) });
  }
};
