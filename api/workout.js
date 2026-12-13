// POST /api/workout  { date, start, reps, rest, sets }  -> upsert dell'allenamento
//
// Canale usato dall'app Garmin per mandare le SERIE dell'allenamento (non il
// totale del giorno, che resta su /api/watch). Formato compatto "sets":
//   "12:25:45,10:30:60"  ->  ripetute:durata serie:recupero (secondi)
//
// Il sito conserva le serie per giorno: da qui /api/watch-fit costruisce il FIT
// con i messaggi `set` veri (esercizio Push-up) da importare in Garmin Connect.
// L'upsert è idempotente: il watch rimanda lo stato completo a ogni serie
// confermata e all'uscita, senza contare doppio.

const { getSql, json, isValidDate, ensureWatchTables } = require('./db');

const MAX_SETS = 60;
const MAX_REPS = 100000;
const MAX_SECONDS = 86400;

// "12:25:45,10:30:60" -> [{ reps: 12, work: 25, rest: 45 }, ...]
function parseSets(value) {
  if (typeof value !== 'string' || value.length === 0) return null;
  const items = value.split(',');
  if (items.length > MAX_SETS) return null;

  const out = [];
  for (const item of items) {
    const parts = item.split(':');
    if (parts.length !== 3) return null;
    const reps = Number(parts[0]);
    const work = Number(parts[1]);
    const rest = Number(parts[2]);
    if (!Number.isInteger(reps) || reps < 1 || reps > 10000) return null;
    if (!Number.isInteger(work) || work < 0 || work > MAX_SECONDS) return null;
    if (!Number.isInteger(rest) || rest < 0 || rest > MAX_SECONDS) return null;
    out.push({ reps, work, rest });
  }
  return out.length ? out : null;
}

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST,OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') {
    res.statusCode = 204;
    return res.end();
  }
  if (req.method !== 'POST') {
    res.setHeader('Allow', 'POST,OPTIONS');
    return json(res, 405, { error: 'Metodo non supportato.' });
  }

  let body;
  try {
    body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
  } catch (e) {
    return json(res, 400, { error: 'JSON non valido.' });
  }

  const date = body.date;
  if (!isValidDate(date)) {
    return json(res, 400, { error: 'Data non valida (usa YYYY-MM-DD).' });
  }

  const sets = parseSets(body.sets);
  if (!sets) {
    return json(res, 400, {
      error: 'Campo "sets" non valido (usa "ripetute:durata:recupero,...").',
    });
  }

  const reps = body.reps;
  if (!Number.isInteger(reps) || reps < 0 || reps > MAX_REPS) {
    return json(res, 400, { error: 'Campo "reps" non valido (intero 0..' + MAX_REPS + ').' });
  }

  const rest = body.rest;
  if (!Number.isInteger(rest) || rest < 0 || rest > 24 * 3600) {
    return json(res, 400, { error: 'Campo "rest" non valido (secondi).' });
  }

  // secondi epoch dell'inizio allenamento: serve al FIT per l'ora dell'attività
  const start = Number.isInteger(body.start) && body.start > 0 ? body.start : null;

  let sql;
  try {
    sql = getSql();
  } catch (e) {
    return json(res, 500, { error: 'DATABASE_URL non configurata.' });
  }

  try {
    await ensureWatchTables(sql);   // primo uso: crea le tabelle se mancano
    const jsonSets = JSON.stringify(sets);
    if (start) {
      await sql`
        INSERT INTO watch_workouts (day, reps, rest, start_ts, sets)
        VALUES (${date}, ${reps}, ${rest}, to_timestamp(${start}::double precision), ${jsonSets}::jsonb)
        ON CONFLICT (day) DO UPDATE SET
          reps = EXCLUDED.reps, rest = EXCLUDED.rest,
          start_ts = EXCLUDED.start_ts, sets = EXCLUDED.sets, updated_at = NOW()
      `;
    } else {
      await sql`
        INSERT INTO watch_workouts (day, reps, rest, sets)
        VALUES (${date}, ${reps}, ${rest}, ${jsonSets}::jsonb)
        ON CONFLICT (day) DO UPDATE SET
          reps = EXCLUDED.reps, rest = EXCLUDED.rest,
          sets = EXCLUDED.sets, updated_at = NOW()
      `;
    }
    return json(res, 200, { ok: true, date, reps, rest, sets: sets.length });
  } catch (e) {
    console.error('[api/workout]', e);
    const msg = String((e && e.message) || e);
    const hint = /watch_workouts/.test(msg)
      ? ' Tabella mancante: esegui schema.sql in Neon.'
      : '';
    return json(res, 500, { error: 'Errore database: ' + msg + hint });
  }
};
