// GET /api/watch-fit?date=YYYY-MM-DD  -> file .fit dell'allenamento del giorno
//
// Costruisce al volo un file FIT con i messaggi `set` (esercizio Push-up, serie
// attive e recuperi) dalle serie arrivate dal watch. Il file va importato a mano
// in Garmin Connect (o caricato su Strava): è così che l'attività mostra gli
// esercizi, il volume e la muscle map, cose che Connect IQ non può scrivere.
//
// Tabella attesa (vedi schema.sql): watch_workouts(day, reps, rest, start_ts, sets)

const { getSql, json, isValidDate } = require('./db');
const { buildStrengthFit } = require('./fit');

const queryDate = (req) => {
  if (req.query && req.query.date) return req.query.date;
  if (!req.url || !req.url.includes('?')) return null;
  return new URL(req.url, 'http://localhost').searchParams.get('date');
};

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  if (req.method === 'OPTIONS') {
    res.statusCode = 204;
    return res.end();
  }
  if (req.method !== 'GET') {
    res.setHeader('Allow', 'GET,OPTIONS');
    return json(res, 405, { error: 'Metodo non supportato.' });
  }

  const date = queryDate(req);
  if (!isValidDate(date)) {
    return json(res, 400, { error: 'Data non valida (usa YYYY-MM-DD).' });
  }

  let sql;
  try {
    sql = getSql();
  } catch (e) {
    return json(res, 500, { error: 'DATABASE_URL non configurata.' });
  }

  try {
    const rows = await sql`
      SELECT reps, rest, start_ts, sets FROM watch_workouts WHERE day = ${date}
    `;
    if (!rows.length) {
      return json(res, 404, {
        error: 'Nessun allenamento dal watch per ' + date + '.',
      });
    }

    const sets = rows[0].sets;
    if (!Array.isArray(sets) || !sets.length) {
      return json(res, 404, {
        error: 'Nessuna serie registrata per ' + date + '.',
      });
    }

    const rawStart = rows[0].start_ts;
    const startDate = rawStart ? new Date(rawStart) : new Date();
    const start = Number.isNaN(startDate.getTime())
      ? Math.floor(Date.now() / 1000)
      : Math.floor(startDate.getTime() / 1000);

    const fit = buildStrengthFit({ start, sets });

    res.statusCode = 200;
    res.setHeader('Content-Type', 'application/vnd.garmin.fit');
    res.setHeader('Content-Disposition', 'attachment; filename="flessioni-' + date + '.fit"');
    res.setHeader('Content-Length', String(fit.length));
    res.setHeader('Cache-Control', 'no-store');
    return res.end(fit);
  } catch (e) {
    console.error('[api/watch-fit]', e);
    const msg = String((e && e.message) || e);
    const hint = /watch_workouts/.test(msg)
      ? ' Tabella mancante: esegui schema.sql in Neon.'
      : '';
    return json(res, 500, { error: 'Errore database: ' + msg + hint });
  }
};
