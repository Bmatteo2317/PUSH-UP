# Push-Up Tracker — Vercel + Neon

App statica (`index.html`) + Serverless API (`/api/workouts`) + Postgres su Neon.

Versione da polso per Garmin Venu 4 (Connect IQ, solo flessioni, grafica minima, allenamento
sincronizzato in Garmin Connect e totale del giorno inviato a `/api/watch`): [`garmin/`](garmin/README.md).

## Anteprima

| Home | Numeri | Obiettivi | Community |
| --- | --- | --- | --- |
| <img src="screenshots/home.png" width="200" alt="Home con totale del giorno, obiettivo e timer"> | <img src="screenshots/stats.png" width="200" alt="Statistiche, record e grafici"> | <img src="screenshots/goals.png" width="200" alt="Streak e obiettivi"> | <img src="screenshots/rank.png" width="200" alt="Classifica community"> |

<img src="screenshots/sheet.png" width="200" alt="Bottom sheet per inserire una serie rapida">

## 1. Crea il database Neon

1. Vai su https://neon.tech → New Project (region vicina, es. EU West).
2. Apri **SQL Editor** e incolla il contenuto di `schema.sql` → Run.
3. Vai su **Connect** → copia la **pooled connection string**, es:
   `postgresql://user:pass@ep-xxx-pooler.eu-west-1.aws.neon.tech/dbname?sslmode=require`

## 2. Deploy su Vercel

```bash
npm i -g vercel
vercel          # primo deploy (anteprima)
```

Poi imposta la variabile d'ambiente (oppure da Dashboard → Project → Settings → Environment Variables):

```bash
vercel env add DATABASE_URL production
# incolla la connection string di Neon
vercel --prod
```

Oppure da Dashboard Vercel:
- **Settings → Environment Variables** → `DATABASE_URL` = connection string Neon (tutti gli env: Production, Preview, Development).
- Oppure usa l'integrazione ufficiale: **Storage → Connect → Neon**.

## 3. Test locale

```bash
npm install
# crea .env da .env.example con la tua DATABASE_URL
vercel dev
# apri http://localhost:3000
```

## Struttura

```
index.html          → frontend single-file (offline-first su localStorage)
fonts/              → Inter + Space Grotesk self-hosted (woff2, nessuna CDN a runtime)
icon.svg            → marchio app (vettoriale)
icon-192/512.png    → icone PWA
apple-touch-icon.png→ icona iOS 180×180
api/
  db.js             → client @neondatabase/serverless + validazioni
  workouts.js       → GET/POST/DELETE allenamenti
  publish.js        → upsert anonimo per la classifica
  leaderboard.js    → top-10 + percentili
  watch.js          → totale flessioni inviato dal watch Garmin (tabella watch_reps)
schema.sql          → tabelle workouts + watch_reps + community_stats su Neon
package.json        → dipendenza @neondatabase/serverless
vercel.json         → runtime nodejs22.x per /api
pushup-tracker.html → originale (solo localStorage, tenuto per riferimento)
```

## Design system

L'interfaccia è un unico file, senza framework e senza richieste esterne a runtime.

- **Palette** — base grafite `#07080a`, superfici a due livelli, hairline `rgba(255,255,255,.065)`, accento volt `#c8f751` per le azioni primarie e i dati chiave. Ogni variante (Larghe, Strette, Diamond) ha un colore semantico usato solo per indicatori, barre e chip.
- **Tipografia** — Space Grotesk per titoli e numeri (tabular), Inter per il testo. Font self-hosted in `fonts/`, quindi il layout resta identico anche offline.
- **Icone** — set SVG inline da 24px (`const P` in `index.html`), niente emoji nell'interfaccia.
- **Componenti** — card a 18px di raggio, controlli a 46–54px di altezza per il touch, segmented control, stepper numerico, bottom sheet per la serie rapida, barra di salvataggio sticky.
- **Accessibilità** — focus visibile, `aria-label` sui controlli icona, contrasto testo ≥ 4.5:1, rispetto di `prefers-reduced-motion`.
- **Mobile-first** — colonna max 540px, aree sicure iOS (`safe-area-inset-*`), nessun `backdrop-filter` (più fluido su dispositivi economici).

## API

- `GET /api/workouts` → `{ "2026-09-01": {wide:[20,15], close:[10], diamond:[]} }`
- `GET /api/pushup-streak` → `{ ok:true, days:["2026-09-01", ...] }` (giorni con almeno una flessione, da sito + watch; letto dal widget delle streak)
- La Home viene costruita da `node build.js` in `dist/`: copia `index.html` e aggiunge `cloud-sync.js`, che tiene allineati i giorni del telefono con `/api/workouts`
- `POST /api/workouts` body `{date:"YYYY-MM-DD", entry:{wide:[],close:[],diamond:[]}}` → upsert (totale 0 = cancella)
- `DELETE /api/workouts?date=YYYY-MM-DD` → cancella giornata
- `POST /api/watch` body `{date:"YYYY-MM-DD", reps:N}` → upsert del **totale del giorno** dal watch (idempotente, non tocca `workouts`)
- `GET /api/watch?date=YYYY-MM-DD` → `{date, reps, sets, rest}` (per verificare che il watch stia inviando)
- `POST /api/workout` body `{date, start, reps, rest, sets:"12:25:45,..."}` → upsert delle **serie** dal watch (`ripetute:durata:recupero`, secondi) in `watch_workouts`
- `GET /api/watch-fit?date=YYYY-MM-DD` → file **FIT** dell'allenamento con i messaggi `set` (esercizio Push-up) da importare in Garmin Connect o Strava
- Home → card **Dal watch · Garmin**: legge `GET /api/watch` e mostra le flessioni arrivate dal watch per il giorno visualizzato, con il pulsante **Scarica FIT** quando ci sono serie (sola lettura, con pulsante di aggiornamento)
- `GET /api/health` → diagnostica `{ ok, databaseUrlConfigured, tableExists, count, error }`

Il frontend mostra **"Connesso a Neon ☁️"** oppure **"Offline — uso dati locali"** se `DATABASE_URL` manca o il DB non risponde.

## I dati non si salvano su Neon? Checklist

L'app ora mostra un **avviso arancione con la causa esatta** direttamente in Home. Le cause più comuni:

1. **`DATABASE_URL non configurata`** → Vercel Dashboard → Project → Settings → Environment Variables → aggiungi `DATABASE_URL` (connection string *pooled* di Neon) per Production + Preview + Development → **redeploy** (senza redeploy la variabile non viene applicata).
2. **Tabella mancante** (`relation "workouts" does not exist`) → Neon Dashboard → SQL Editor → incolla `schema.sql` → Run.
3. **Stai aprendo `index.html` come file locale** (`file://...`) → le `/api` non esistono: apri l'URL Vercel oppure `vercel dev` in locale.
4. **Test rapido**: apri nel browser `https://push-up-sigma.vercel.app/api/health` — ti dice se manca la variabile, la tabella, o quante righe ci sono (`count`).

Dopo aver salvato almeno una giornata con ☁️, verifica su Neon: SQL Editor → `SELECT * FROM workouts;`

## Classifica community 🌍 (v2, opt-in anonimo)

I dati personali (serie, giorni, obiettivi) restano **solo in `localStorage`**. Sul cloud finiscono
solo aggregati anonimi, e solo se l'utente entra in classifica dal tab **Rank**.

- Tabella: `community_stats` (in `schema.sql` — rieseguilo nel SQL Editor di Neon per crearla)
- `POST /api/publish` → upsert anonimo `{user_id, nickname, pb, totalAll, daysTrained, weekTotal, streakCur}`
  (pubblicato in fire-and-forget a ogni salvataggio, senza rallentare l'app)
- `GET /api/leaderboard?by=day|week|total|streak&user_id=...&limit=10` → top-10 + rank/percentili
- Frontend: tab Rank con opt-in, nickname, 4 card percentile ("superi il P%"), top-10 per metrica, posizione personale e cache locale quando offline
