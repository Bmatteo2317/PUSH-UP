// GET  /api/watch?date=YYYY-MM-DD -> { date, reps }
// POST /api/watch                 { date, reps } -> upsert del TOTALE del giorno
//
// Canale usato dall'app Garmin: il watch manda il totale di oggi, non il singolo +1.
// L'upsert rende l'invio idempotente: una richiesta ripetuta o arrivata in ritardo
// non conta doppio. I dati restano separati dalla tabella `workouts`, così ciò che
// inserisci dal telefono non viene sovrascritto.
//
// Tabella attesa (vedi schema.sql): watch_reps(day DATE PK, reps INT, updated_at)

const { getSql, json, isValidDate, ensureWatchTables } = require('./db');

const MAX_REPS = 100000;

const queryDate = (req) => {
  if (req.query && req.query.date) return req.query.date;
  if (!req.url || !req.url.includes('?')) return null;
  return new URL(req.url, 'http://localhost').searchParams.get('date');
};

module.exports = async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET,POST,OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  if (req.method === 'OPTIONS') {
    res.statusCode = 204;
    return res.end();
  }

  let sql;
  try {
    sql = getSql();
  } catch (e) {
    return json(res, 500, { error: 'DATABASE_URL non configurata.' });
  }

  try {
    // Primo uso: crea le tabelle del watch se il DB è più vecchio di schema.sql.
    // Se non si può, il totale resta comunque leggibile/scrivibile.
    try {
      await ensureWatchTables(sql);
    } catch (e) {
      console.error('[api/watch] tabelle watch', e);
    }

    if (req.method !== 'GET' && req.method !== 'POST') {
      res.setHeader('Allow', 'GET,POST,OPTIONS');
      return json(res, 405, { error: 'Metodo non supportato.' });
    }

    const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
    const date = req.method === 'POST' ? body.date : queryDate(req);
    if (!isValidDate(date)) {
      return json(res, 400, { error: 'Data non valida (usa YYYY-MM-DD).' });
    }

    if (req.method === 'GET') {
      const rows = await sql`SELECT reps FROM watch_reps WHERE day = ${date}`;
      // Le serie (per il FIT scaricabile) arrivano da /api/workout: se la
      // tabella non c'è ancora la lettura del totale resta valida lo stesso.
      let workout = { sets: 0, rest: 0 };
      try {
        const w = await sql`
          SELECT rest, jsonb_array_length(sets) AS n FROM watch_workouts WHERE day = ${date}
        `;
        if (w.length) workout = { sets: w[0].n, rest: w[0].rest };
      } catch (e) {
        // tabella watch_workouts non ancora creata
      }
      return json(res, 200, {
        date,
        reps: rows.length ? rows[0].reps : 0,
        sets: workout.sets,
        rest: workout.rest,
      });
    }

    const reps = body.reps;
    if (!Number.isInteger(reps) || reps < 0 || reps > MAX_REPS) {
      return json(res, 400, { error: 'Campo "reps" non valido (intero 0..' + MAX_REPS + ').' });
    }

    await sql`
      INSERT INTO watch_reps (day, reps) VALUES (${date}, ${reps})
      ON CONFLICT (day) DO UPDATE SET reps = EXCLUDED.reps, updated_at = NOW()
    `;
    return json(res, 200, { ok: true, date, reps });
  } catch (e) {
    console.error('[api/watch]', e);
    return json(res, 500, { error: 'Errore database: ' + String((e && e.message) || e) });
  }
};
