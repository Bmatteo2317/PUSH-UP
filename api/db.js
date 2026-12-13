// Helper condiviso: client Neon HTTP (funziona su Vercel Serverless, no pool TCP).
// Richiede env var DATABASE_URL (Neon pooled connection string).
const { neon } = require('@neondatabase/serverless');

let _sql = null;

function getSql() {
  if (_sql) return _sql;
  const url = process.env.DATABASE_URL;
  if (!url) {
    const err = new Error('DATABASE_URL non configurata');
    err.statusCode = 500;
    throw err;
  }
  _sql = neon(url);
  return _sql;
}

function json(res, status, data) {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.end(JSON.stringify(data));
}

function isValidDate(s) {
  return typeof s === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(s) && !isNaN(new Date(s + 'T00:00:00').getTime());
}

function isValidSeries(v) {
  return Array.isArray(v) && v.every((n) => Number.isInteger(n) && n >= 0 && n <= 10000);
}

// Le tabelle del watch possono mancare se schema.sql non è stato rieseguito
// dopo il loro arrivo. Le crea la prima volta che servono: stessa DDL di
// schema.sql, idempotente, una sola volta per istanza della funzione.
let _watchReady = null;
function ensureWatchTables(sql) {
  if (!_watchReady) {
    _watchReady = (async () => {
      await sql`
        CREATE TABLE IF NOT EXISTS watch_reps (
          day        DATE PRIMARY KEY,
          reps       INT NOT NULL DEFAULT 0,
          updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        )
      `;
      await sql`
        CREATE TABLE IF NOT EXISTS watch_workouts (
          day        DATE PRIMARY KEY,
          reps       INT NOT NULL DEFAULT 0,
          rest       INT NOT NULL DEFAULT 0,
          start_ts   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
          sets       JSONB NOT NULL DEFAULT '[]'::jsonb,
          updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        )
      `;
    })().catch((e) => {
      _watchReady = null;   // riprova alla prossima richiesta
      throw e;
    });
  }
  return _watchReady;
}

module.exports = { getSql, json, isValidDate, isValidSeries, ensureWatchTables };
