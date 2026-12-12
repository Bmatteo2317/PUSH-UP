# Flessioni — app Garmin (Connect IQ)

Versione da polso del tracker: **solo flessioni**, un numero e una linea, nessuna impostazione.
Il flusso è quello delle ripetute Garmin: tap per aprire l'attività, ripetute e recuperi alternati
col tasto in basso, tipo scelto a fine ripetuta.

| Cosa | Come |
| --- | --- |
| Aprire l'attività | tap sullo schermo |
| Ripetuta in corso | i tap sommano il passo scelto (**-5 / +5 / +10 / +20**, si parte da +5) |
| Correggere una flessione di troppo | passo **-5**: toglie 5 e non scende mai sotto zero |
| Cambiare passo | swipe **su** / **giù** durante la ripetuta |
| Fine ripetuta → parte il recupero | tasto in basso a destra (**esc**) |
| Fine recupero → parte la ripetuta | tasto in basso a destra, **dopo** aver chiuso il tipo: chiudere il tipo non fa ripartire nulla da solo |
| Tipo della ripetuta | chiesto a fine ripetuta mentre il recupero scorre: **Larghe / Strette / Diamond**; swipe per scorrere, tap **sulla riga toccata** per sceglierla (fuori dalle righe il tap non fa niente) |
| Fine allenamento | tasto in alto a destra (**enter**): apre il **RESOCONTO** |
| Salvare | nel resoconto, **enter** di nuovo: salva la sessione FIT, manda il totale al sito ed esce |
| Torna indietro dal resoconto | tasto in basso: si riprende dalla fase in cui eri, senza salvare |
| Uscire | da fermo **esc** esce come sempre; durante l'allenamento **esc** cambia fase
| Obiettivo | 100 al giorno, si cambia nella costante `DAILY_GOAL` in `source/PushUpView.mc` |
| Reset automatico | a mezzanotte i contatori del giorno prima vengono azzerati |
| Telefono (Garmin Connect) | l'allenamento finisce in una sessione FIT di tipo *forza*, un giro per ogni cambio di fase, con flessioni, serie e recupero come dati di riepilogo dell'attività |
| Sito Push-Up Tracker | a ogni ripetuta confermata si aggiorna il totale del giorno su `/api/watch` (se configurato) |
| FIT con gli esercizi | l'app manda anche le serie (`/api/workout`); dal sito scarichi un `.fit` con i messaggi `set` (Push-up) da importare a mano in Garmin Connect / Strava |

## Input: cosa arriva davvero dal Venu 4

Il Venu 4 ha due soli tasti (`enter`, `esc`) più il touch screen. I comportamenti mappati dal
device (campo `display.behaviors` in `simulator.json` della definizione `venu445mm`) sono:

| Gesto | Comportamento di sistema | Gestito da |
| --- | --- | --- |
| tap | `onSelect` → poi `onTap` | apre l'attività, somma il passo, conferma il tipo |
| tasto enter (alto destra) | `onSelect` → poi `onKey(KEY_ENTER)` | fine allenamento |
| tasto esc (basso destra) | `onBack` | cambia fase (o esce, se l'attività non è aperta) |
| swipe su | `nextPage` | passo successivo, tipo successivo |
| swipe giù | `previousPage` | passo precedente, tipo precedente |
| swipe destra | `onBack` | come il tasto esc |
| swipe sinistra | nessun comportamento | ignorato |
| hold | nessun comportamento | ignorato |

Sul Venu 4 **tap e tasto enter finiscono entrambi su `onSelect`**, quindi il delegate non li
gestisce lì: `onSelect` restituisce `false` e il sistema inoltra l'input a `onKey` (tasto) o a
`onTap` (dito), come documentato in `BehaviorDelegate` ("se un behavior restituisce true, la
funzione `InputDelegate` corrispondente non viene chiamata"). È questo che permette al tap di
sommare e al tasto di chiudere l'allenamento.

Il tasto in basso (es `onBack`) è l'unico modo di alternare ripetuta e recupero, quindi mentre
l'allenamento è aperto viene consumato (`onBack` restituisce `true`) e l'app non esce; per uscire
c'è il tasto in alto, che salva la sessione FIT e chiude. Da fermo `onBack` torna al sistema e
l'app esce normalmente. Lo swipe verso destra genera lo stesso `onBack`: durante l'allenamento
cambia fase anche lui.

## Collegamento con l'app del telefono (Garmin Connect)

Non serve installare nulla sul telefono: basta che il watch sia accoppiato con **Garmin Connect**.

- Al primo tap l'app apre una registrazione FIT
  (`Toybox.ActivityRecording`, permesso `Fit` dichiarato nel `manifest.xml`) di tipo
  *Allenamento forza*.
- I numeri dell'allenamento entrano nel FIT come campi aggiunti (`Toybox.FitContributor`,
  permesso `FitContributor`), agganciati al messaggio di sessione (`MESG_TYPE_SESSION`), cioè al
  riepilogo che Garmin Connect mostra per l'attività: **Flessioni** (`reps`), **Serie**
  (`serie`) e **Recupero** (secondi totali di riposo). I valori vengono riscritti subito prima
  di `stop()` / `save()`, perché il messaggio di sessione si finalizza alla chiusura.
- Il recupero si somma da solo: ogni riposo parte a fine ripetuta e si chiude quando parte la
  ripetuta dopo (o quando salvi), quindi il tempo passato sul resoconto non si perde e anche
  l'ultimo recupero interrotto entra nel totale.
- Ogni cambio di fase aggiunge un giro: **N ripetute + N recuperi = 2N giri**, quindi nel FIT
  ripetute e recuperi restano separati anche come durata.
- Uscendo dall'app la sessione viene salvata (`onStop`) e sincronizzata: la trovi in
  Garmin Connect → **Attività** con il nome *Flessioni*, con durata e frequenza cardiaca
  registrate dal watch.
- Il salvataggio avviene prima di terminare: `session.save()` scrive il FIT, l'app mostra
  `SALVATO` e solo dopo ~1 secondo chiama `System.exit()`. Chiudere subito dopo il salvataggio
  è il modo più comune di perdere l'attività (il file non viene finalizzato).
- L'esito di creazione e salvataggio finisce in `GARMIN/APPS/LOGS/CIQ_LOG.YML`
  (`Flessioni: sessione FIT avviata`, `Flessioni: campo FIT Flessioni creato`,
  `Flessioni: save=true reps=45 serie=3 recupero=120`): se l'attività non arriva su Garmin
  Connect, quel log dice subito se il problema è sul watch o nella sincronizzazione.

### Secondo canale: il sito Push-Up Tracker

Oltre alla sessione FIT, il watch manda il **totale di oggi** a `POST /api/watch` del sito
(vedi [`api/watch.js`](../api/watch.js)). Non serve un'app companion: la richiesta la inoltra
il telefono accoppiato tramite Garmin Connect.

1. Nel sito, esegui di nuovo `schema.sql` in Neon (crea la tabella `watch_reps`, separata da
   `workouts`: quello che inserisci dal telefono non viene sovrascritto).
2. Deploy del sito su Vercel come già fai (`api/watch.js` fa parte dello stesso progetto).
3. In [`source/Web.mc`](source/Web.mc) sostituisci il segnaposto con il tuo dominio:
   `const API_URL = "https://TUO-APP.vercel.app/api/watch";`
4. Ricompila (`./build.sh`) e ricopia il `.prg` sul watch.

Si manda il totale, non il singolo +1, e l'endpoint fa upsert: una richiesta ripetuta o
arrivata in ritardo non conta doppio. Il conteggio non aspetta mai la rete: la richiesta è
asincrona, se il telefono o la rete non ci sono l'invio resta arretrato e riprova alla
flessione successiva, alla riapertura dell'app e all'uscita.
L'unica cosa che si perde è l'ultimo invio se chiudi l'app senza telefono collegato: il
totale del giorno viene comunque rimandato alla riapertura successiva.

Verifica: nella **Home del sito** la card *Dal watch · Garmin* mostra le flessioni arrivate dal
watch per il giorno visualizzato, con un pulsante per rileggerle. In alternativa apri
`https://TUO-APP.vercel.app/api/watch?date=2026-11-30`, che risponde
`{ "date": "2026-11-30", "reps": 42, "sets": 3, "rest": 125 }`.

### Terzo canale: serie → FIT con gli esercizi (import manuale)

La scheda forza di Garmin Connect e la *muscle map* di Strava nascono solo dai messaggi
FIT `set` (categoria esercizio, ripetute, durata), che Connect IQ non sa scrivere. Il sito
però sa costruirli: il watch manda le serie, il sito genera il FIT, tu lo importi.

1. L'app manda a `POST /api/workout` lo stato completo dell'allenamento a ogni serie
   confermata, quando un recupero si chiude e all'uscita:
   `{"date":"2026-12-12","start":1765539000,"reps":30,"rest":105,"sets":"12:25:45,10:30:60"}`
   (`sets` = `ripetute:durata serie:recupero`, secondi). Ogni invio sostituisce il
   precedente: è un upsert per giorno, nessun doppio conteggio.
2. Il sito li salva in `watch_workouts` (esegui di nuovo `schema.sql` in Neon).
3. Dal telefono apri la Home del sito, card **Dal watch · Garmin**, e tocca
   **Scarica FIT · N serie** (oppure apri `/api/watch-fit?date=2026-12-12`). Ottieni
   `flessioni-2026-12-12.fit`.
4. Importalo: Garmin Connect → icona cloud in alto a destra → **Importa dati** → scegli il
   file. Su Strava: [strava.com/upload](https://www.strava.com/upload/select) → scegli il file.
   Ora l'attività ha una serie `Push-up` per ogni serie vera, con ripetute, durata e
   recuperi, quindi Garmin Connect mostra esercizi/serie e Strava la muscle map.

Cosa resta automatico e cosa no:

- **automatico**: l'attività FIT registrata dal watch (durata, frequenza cardiaca, campi
  Flessioni/Serie/Recupero); il totale del giorno sul sito; il file `.fit` con gli esercizi,
  generato dal sito appena le serie arrivano;
- **manuale**: l'import del `.fit` in Garmin Connect o su Strava. Un'attività importata è
  una **seconda attività**: quella registrata dal watch resta com'è, quindi nello stesso
  giorno ne vedi due (una senza esercizi, una con). Se non vuoi il doppio, importa il
  `.fit` e cancella l'attività del watch, oppure tieni solo quella del watch;
- il `.fit` generato dal sito non ha GPS e non ha frequenza cardiaca (il watch non la manda
  al sito): ha serie, ripetute, durate e recuperi, ed è quello che serve per esercizi e
  muscle map. L'ora dell'attività è quella di inizio allenamento sul watch;
- nessun dato viene riscritto su Garmin Connect al posto tuo: l'import è sempre manuale.

Se `watch_workouts` non esiste ancora, `/api/workout` risponde con l'errore e il suggerimento
di eseguire `schema.sql`; `/api/watch` continua a funzionare.

Limiti di questa integrazione:

- con il segnaposto `TUO-APP` lasciato in `API_URL` l'invio è spento (nessuna richiesta inutile);
- serve il telefono accoppiato con Garmin Connect e la rete: da soli il watch non ha internet.

Limiti della sessione FIT:

- una sessione per apertura dell'app: se apri l'app tre volte in un giorno ottieni tre attività;
- flessioni, serie e recupero sono campi aggiunti dell'app: compaiono accanto ai dati
  dell'attività, ma non alimentano i contatori nativi della scheda forza (serie, riposo,
  volume) né la *muscle map* di Strava. Quelli Garmin li riempie solo con i messaggi FIT
  `set` (categoria esercizio, ripetute, peso, durata), che Connect IQ non sa scrivere:
  `ActivityRecording` sa aggiungere giri e campi, non serie. Per questo l'attività resta di
  tipo forza ma senza esercizi dentro;
- la *muscle map* di Strava nasce dagli esercizi registrati nell'attività: in automatico dal
  watch non arriva, ma il `.fit` generato dal sito li contiene (vedi *Terzo canale*) e va
  importato a mano; in alternativa puoi aggiungerli dal *workout log* dell'attività su Strava;
- se il watch si spegne prima di uscire dall'app, la sessione non viene salvata;
- il totale giornaliero resta comunque sul watch (`Application.Storage`), indipendente dal FIT.

## Le cinque schermate

Stessa griglia su tutte: pillola di fase in alto (`OGGI`, `RIPETUTA`, `RECUPERO`, `RESOCONTO`),
contenuto centrale, riga sottile e suggerimento in basso.

- **Oggi** (fermo) — numero centrale (`FONT_NUMBER_THAI_HOT`), barra obiettivo 4 px in volt
  `#C8F751` (a obiettivo raggiunto il numero diventa volt), `OBIETTIVO 100` a sinistra e la
  ripartizione `L 20  S 10  D 5` a destra, in basso `TAP · INIZIA`.
- **Ripetuta** — numero della ripetuta e quattro pillole `-5 +5 +10 +20`, quella attiva piena in
  volt con testo nero, le altre in grafite con testo grigio; in basso `SOTTO · RECUPERO`.
- **Tipo** — pillola `RECUPERO`, `QUALE TIPO?`, la ripetuta chiusa con il tempo di recupero e le
  tre righe arrotondate `LARGHE / STRETTE / DIAMOND`, quella scelta piena in volt. Il tap
  sceglie la riga sotto il dito, non quella evidenziata dallo swipe.
- **Recupero** — cronometro in `FONT_NUMBER_MEDIUM`, `OGGI n` sotto, `SOTTO · RIPETUTA`.
- **Resoconto** — `OGGI 45  3 SERIE  6:32`, totale grande, ripartizione e `RECUPERO 3:20`; se
  resta una ripetuta non classificata mostra `12 DI CHE TIPO?` con le tre righe, così la scegli
  prima di salvare.
  In basso `SOTTO TORNA · ENTER SALVA` (o `TAP SCEGLI · ENTER SALVA`).

Adattata a 454×454 (45 mm) e 390×390 (41 mm).

## Passaggi di stato

| Da | Input | A |
| --- | --- | --- |
| fermo | tap | ripetuta (parte anche la sessione FIT) |
| ripetuta | tap / swipe su-giù | resta: somma il passo / cambia passo |
| ripetuta | sotto | tipo + recupero (solo con almeno 1 flessione) |
| tipo | tap su una riga | recupero con quel tipo (la ripetuta entra nel totale) |
| tipo | sotto | chiude la ripetuta e resta in recupero (la ripetuta dopo parte con un'altra pressione) |
| recupero | sotto | ripetuta successiva |
| qualsiasi fase | sopra | resoconto |
| resoconto | tap su una riga | assegna la ripetuta in sospeso a **quel** tipo; fuori dalle righe niente |
| resoconto | sotto | torna alla fase di prima, senza salvare |
| resoconto | sopra | solo a ripetuta classificata: salva la sessione FIT, manda il totale al sito ed esce |
| fermo | sopra | esce |

Casi limite gestiti: **ripetuta a zero** → il tasto sotto non fa niente, non parte il recupero e
non si creano giri FIT; **uscita con enter** → non salva mai di sorpresa, prima mostra il
resoconto, e solo la seconda pressione salva e solo se non resta una ripetuta da classificare
(altrimenti vibra e non salva, il tipo lo sceglie il dito); **chiusura dall'esterno** durante una ripetuta →
`onStop` salva la sessione FIT ma la ripetuta non classificata non entra nel totale;
**riapertura** → si riparte da `OGGI` con i contatori del giorno letti da `Application.Storage`.

## Installazione sul Venu 4

Il `.prg` compilato è già in `dist/` (`flessioni-venu445mm.prg` per il 45 mm,
`flessioni-venu441mm.prg` per il 41 mm).

1. Collega il Venu 4 al computer via USB (il watch compare come unità disco).
2. Copia il `.prg` giusto nella cartella `GARMIN/APPS/` del watch, sovrascrivendo quello vecchio.
3. Scollega in sicurezza: l'app appare nella lista app/attività con il nome **Flessioni**.

Il `.prg` è firmato con una chiave di sviluppo locale: va bene per l'uso personale via USB,
non per pubblicare sul Connect IQ Store.

## Ricompilare

Con VS Code + estensione **Monkey C** di Garmin (SDK installato dall'SDK Manager):

1. Apri questa cartella `garmin/` come progetto.
2. `Monkey C: Build for Device` → Venu 4 45mm (o 41mm).

Da terminale, con SDK e Java nel PATH:

```bash
./build.sh
```

`venu445mm` è il Venu 4 45 mm, `venu441mm` il 41 mm (stessi id usati nel `manifest.xml`).

## File

```
manifest.xml            app watch-app, permessi Fit e FitContributor, prodotti venu445mm/venu441mm
source/PushUpApp.mc     entry point, salva la sessione FIT all'uscita
source/PushUpView.mc    tre schermate (oggi / serie / tipo), passi, vibrazioni, disegno
source/PushUpDelegate.mc input: onKey (tasto) e onTap (dito) separati, swipe su/giù
source/Phone.mc         sessione FIT verso Garmin Connect (un giro per fase, campi Flessioni/Serie/Recupero)
source/Web.mc           invio del totale di oggi (/api/watch) e delle serie (/api/workout)
source/Store.mc         contatori di oggi per tipo in Application.Storage
resources/              stringhe ita/eng e icona di lancio
```

## Limiti noti

- La sincronizzazione col sito (Push-Up Tracker) richiede `API_URL` impostata e il telefono
  collegato; senza, resta solo Garmin Connect.
- Il conteggio vive in `Application.Storage` sul watch, la sessione FIT non lo rilegge.
- La separazione tasto/dito si appoggia al comportamento documentato di `BehaviorDelegate`:
  provata in compilazione, non ancora su un Venu 4 vero. Se sul watch il tasto facesse la
  stessa cosa del tap, il punto da guardare è `onSelect` in `source/PushUpDelegate.mc`.
- Con l'allenamento aperto il tasto esc non esce più (cambia fase): per chiudere l'app si usa
  il tasto in alto, che apre il resoconto e al secondo tocco salva con `System.exit()`.
- Una ripetuta in corso non è persistita: se l'app viene chiusa dall'esterno (quadrante, spegnimento)
  i colpi contati ma non classificati vanno persi, mentre il resto della giornata resta.
- I contatori per tipo sono nuovi: il vecchio totale salvato nella chiave `reps` non viene
  letto, quindi il giorno dell'aggiornamento riparte da zero.
