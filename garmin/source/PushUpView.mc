using Toybox.Attention;
using Toybox.Graphics;
using Toybox.Lang;
using Toybox.System;
using Toybox.Time;
using Toybox.Timer;
using Toybox.WatchUi as Ui;

// Obiettivo giornaliero: cambia questo numero se vuoi un altro target.
const DAILY_GOAL = 100;

const COLOR_VOLT = 0xC8F751;
const COLOR_TRACK = 0x22262B;
const COLOR_DIM = 0x767C86;

// Fasi, come le ripetute di Garmin: ripetuta -> recupero -> ripetuta...
const MODE_IDLE = 0;     // allenamento non avviato
const MODE_WORK = 1;     // ripetuta in corso
const MODE_TYPE = 2;     // ripetuta finita: di quale tipo era? (il recupero è già partito)
const MODE_REST = 3;     // recupero in corso
const MODE_SUMMARY = 4;  // resoconto prima di salvare l'attività

// Passi selezionabili con swipe su / giù durante la ripetuta: -5 corregge una
// flessione contata per sbaglio, gli altri aggiungono. Si parte da +5.
const STEPS = [-5, 5, 10, 20];

// Misure delle tre righe del tipo: usate dal disegno e dal tocco.
const ROW_H = 42;
const ROW_GAP = 8;

class PushUpView extends Ui.View {

    hidden var mMode as Lang.Number = MODE_IDLE;
    hidden var mBackMode as Lang.Number = MODE_REST;  // dove torna il resoconto
    hidden var mReps as Lang.Number = 0;      // totale di oggi
    hidden var mSet as Lang.Number = 0;       // flessioni della ripetuta in corso
    hidden var mSets as Lang.Number = 0;      // ripetute confermate in questo allenamento
    hidden var mWorkReps as Lang.Number = 0;  // flessioni di questo allenamento (finiscono nel FIT)
    hidden var mStep as Lang.Number = 0;      // indice in STEPS
    hidden var mKind as Lang.Number = 0;      // tipo evidenziato
    hidden var mRestStart as Lang.Number = 0; // secondi di inizio del recupero in corso
    hidden var mRestTotal as Lang.Number = 0; // recupero già accumulato in questo allenamento
    hidden var mRestOpen as Lang.Boolean = false; // c'è un recupero che sta scorrendo
    hidden var mSetStart as Lang.Number = 0;  // inizio della ripetuta in corso
    // Serie dell'allenamento per il FIT del sito: triple (ripetute, durata, recupero).
    hidden var mLog as Lang.Array<Lang.Number> = [];
    hidden var mStartAt as Lang.Number = 0;   // secondi di inizio allenamento
    hidden var mClosed as Lang.Boolean = false; // resoconto confermato: si chiude
    hidden var mTimer as Timer.Timer;

    function initialize() {
        Ui.View.initialize();
        mTimer = new Timer.Timer();
    }

    // onShow arriva anche quando lo schermo si riaccende: non azzera la fase in corso.
    function onShow() as Void {
        mReps = Store.reps();
        Web.rep(mReps);   // recupera gli invii rimasti indietro
        Ui.requestUpdate();
    }

    // Vero quando l'allenamento è aperto: finché lo è, il tasto sotto cambia fase
    // invece di uscire dall'app.
    function isActive() as Lang.Boolean {
        return mMode != MODE_IDLE;
    }

    /* ==================== Input ==================== */

    // Dito sullo schermo: avvia l'attività, somma il passo, sceglie la riga toccata.
    // x, y sono i pixel del punto toccato.
    function screenTap(x as Lang.Number, y as Lang.Number) as Void {
        if (mClosed) {
            return;
        }
        if (mMode == MODE_IDLE) {
            openWorkout();
        } else if (mMode == MODE_WORK) {
            addReps(STEPS[mStep]);
        } else if (mMode == MODE_TYPE) {
            if (!pickRow(y)) {
                return;   // fuori dalle righe: non si conferma niente
            }
            confirmKind();
            buzz(45, 35);
        } else if (mMode == MODE_SUMMARY) {
            if (mSet <= 0 || !pickRow(y)) {
                return;
            }
            settlePending();
            buzz(30, 25);
            Ui.requestUpdate();
        }
    }

    // Tasto in alto: apre il resoconto, poi salva e chiude. Da fermo esce.
    function topButton() as Void {
        if (mClosed) {
            return;
        }
        if (mMode == MODE_IDLE) {
            exitApp();
        } else if (mMode == MODE_SUMMARY) {
            if (mSet > 0) {
                // Una ripetuta è ancora da classificare: enter non le assegna un
                // tipo a caso, deve prima sceglierlo il dito.
                buzz(0, 140);
                return;
            }
            exitApp();   // resoconto rivisto e completo: enter conferma e salva
        } else {
            mBackMode = mMode;
            mMode = MODE_SUMMARY;
            mTimer.stop();
            buzz(50, 40);
            Ui.requestUpdate();
        }
    }

    // Tasto in basso: alterna ripetuta e recupero; nel resoconto torna indietro.
    function bottomButton() as Void {
        if (mClosed) {
            return;
        }
        if (mMode == MODE_WORK) {
            endRep();
        } else if (mMode == MODE_TYPE) {
            confirmKind();   // chiude la ripetuta e resta in recupero
        } else if (mMode == MODE_REST) {
            Phone.lap();   // fine recupero
            startWork();   // chiude il recupero e apre la ripetuta
        } else if (mMode == MODE_SUMMARY) {
            // Torna dove si era; se la ripetuta in sospeso è stata classificata
            // qui, non c'è più niente da chiedere e si torna al recupero.
            mMode = (mBackMode == MODE_TYPE && mSet <= 0) ? MODE_REST : mBackMode;
            if (mMode == MODE_TYPE || mMode == MODE_REST) {
                startTimer();   // il recupero è rimasto fermo solo per il resoconto
            }
            Ui.requestUpdate();
        }
    }

    function swipe(forward as Lang.Boolean) as Void {
        if (mClosed) {
            return;
        }
        if (mMode == MODE_WORK) {
            mStep = wrap(mStep + (forward ? 1 : -1), STEPS.size());
        } else if (mMode == MODE_TYPE || (mMode == MODE_SUMMARY && mSet > 0)) {
            mKind = wrap(mKind + (forward ? 1 : -1), 3);
        } else {
            return;
        }
        Ui.requestUpdate();
    }

    /* ==================== Fasi ==================== */

    function openWorkout() as Void {
        mStartAt = Time.now().value();
        mSets = 0;
        mWorkReps = 0;
        mRestTotal = 0;
        mRestOpen = false;
        mLog = [];
        Phone.begin();
        startWork();
    }

    function startWork() as Void {
        closeRest();   // il recupero appena finito entra nel totale
        sendDetails(); // e aggiorna le serie sul sito
        mMode = MODE_WORK;
        mSet = 0;
        mStep = 1;   // +5: -5 serve solo a correggere
        mSetStart = Time.now().value();
        mTimer.stop();
        buzz(50, 40);
        Ui.requestUpdate();
    }

    function addReps(n as Lang.Number) as Void {
        mSet += n;
        if (mSet < 0) {
            mSet = 0;   // il -5 non porta mai sotto zero
        }
        buzz(30, 25);
        Ui.requestUpdate();
    }

    // Ripetuta a zero: il tasto sotto non fa niente, si resta in ripetuta.
    function endRep() as Void {
        if (mSet <= 0) {
            return;
        }
        Phone.lap();   // un giro per fase, come le ripetute Garmin
        var work = Time.now().value() - mSetStart;
        if (work < 1) {
            work = 1;
        }
        mLog.add(mSet);   // ripetute
        mLog.add(work);   // durata della serie
        mLog.add(0);      // recupero: si riempie quando il riposo si chiude
        mMode = MODE_TYPE;
        mKind = 0;
        openRest();
        startTimer();
        buzz(60, 60);
        Ui.requestUpdate();
    }

    function confirmKind() as Void {
        var before = mReps;
        settlePending();
        mMode = MODE_REST;
        if (before < DAILY_GOAL && mReps >= DAILY_GOAL) {
            buzz(80, 120);
            buzz(0, 80);
            buzz(80, 120);
        }
        Ui.requestUpdate();
    }

    // La ripetuta entra nel totale solo qui, quando il tipo è scelto.
    function settlePending() as Void {
        if (mSet <= 0) {
            return;
        }
        Store.add(Store.KINDS[mKind], mSet);
        mWorkReps += mSet;
        mReps = Store.reps();
        mSet = 0;
        mSets += 1;
        Web.rep(mReps);
        // Riepilogo dell'allenamento dentro il FIT: flessioni, serie, recupero.
        Phone.summary(mWorkReps, mSets, restTotal());
        sendDetails();   // serie al sito per il FIT con gli esercizi
    }

    // Chiamata solo quando non resta niente da classificare: niente assegnazioni
    // implicite nell'uscita. Il FIT viene scritto prima che l'app termini, quindi
    // System.exit() arriva un attimo dopo: se si chiude subito il salvataggio si perde.
    function exitApp() as Void {
        if (mClosed) {
            return;
        }
        mClosed = true;
        Web.rep(mReps);
        closeRest();   // anche l'ultimo recupero, se era in corso, entra nel totale
        Phone.summary(mWorkReps, mSets, mRestTotal);
        sendDetails();   // ultimo stato delle serie al sito (per il FIT)
        if (Phone.save()) {
            Ui.requestUpdate();                                 // schermata SALVATO
            mTimer.start(method(:onExitTimer), 1200, false);    // poi System.exit()
        } else {
            System.exit();   // niente FIT da aspettare
        }
    }

    function onExitTimer() as Void {
        System.exit();
    }

    function startTimer() as Void {
        mTimer.start(method(:onTick), 1000, true);
    }

    function onTick() as Void {
        if (mMode == MODE_TYPE || mMode == MODE_REST) {
            Ui.requestUpdate();
        }
    }

    /* ==================== Formattazione ==================== */

    function clock(from as Lang.Number) as Lang.String {
        return duration(Time.now().value() - from);
    }

    function duration(seconds as Lang.Number) as Lang.String {
        if (seconds < 0) {
            seconds = 0;
        }
        return (seconds / 60).toString() + ":" + (seconds % 60).format("%02d");
    }

    /* ---- Recupero: ogni riposo si apre a fine ripetuta e si chiude quando
       parte la ripetuta dopo (o quando salvi), così il tempo si somma. ---- */

    function openRest() as Void {
        mRestStart = Time.now().value();
        mRestOpen = true;
    }

    function restElapsed() as Lang.Number {
        if (!mRestOpen) {
            return 0;
        }
        var seconds = Time.now().value() - mRestStart;
        return (seconds < 0) ? 0 : seconds;
    }

    function restTotal() as Lang.Number {
        return mRestTotal + restElapsed();
    }

    function closeRest() as Void {
        if (!mRestOpen) {
            return;
        }
        var seconds = restElapsed();
        mRestTotal += seconds;
        mRestOpen = false;
        // Il recupero appena chiuso è quello della serie già registrata in coda.
        if (mLog.size() >= 3) {
            var last = mLog.size() - 1;
            mLog[last] = mLog[last] + seconds;
        }
    }

    // "ripetute:durata:recupero,..." per POST /api/workout.
    function setsPayload() as Lang.String {
        var out = "";
        var i = 0;
        while (i + 2 < mLog.size()) {
            if (i > 0) {
                out += ",";
            }
            out += mLog[i].toString() + ":" + mLog[i + 1].toString() + ":" + mLog[i + 2].toString();
            i += 3;
        }
        return out;
    }

    function sendDetails() as Void {
        var payload = setsPayload();
        if (payload.length() == 0) {
            return;   // nessuna serie: niente da mandare
        }
        Web.workout(Store.todayKey(), payload, mWorkReps, mRestTotal, mStartAt);
    }

    function breakdown() as Lang.String {
        return "L " + Store.count(Store.KINDS[0]).toString()
             + "  S " + Store.count(Store.KINDS[1]).toString()
             + "  D " + Store.count(Store.KINDS[2]).toString();
    }

    function kindName(index as Lang.Number) as Lang.String {
        if (index == 0) {
            return Ui.loadResource(Rez.Strings.KindWide);
        }
        if (index == 1) {
            return Ui.loadResource(Rez.Strings.KindClose);
        }
        return Ui.loadResource(Rez.Strings.KindDiamond);
    }

    // Le righe stanno a un'altezza diversa nel tipo e nel resoconto: geometria
    // condivisa fra disegno e tocco.
    function rowsTop(h as Lang.Number) as Lang.Number {
        return (mMode == MODE_SUMMARY) ? (h * 34 / 100) : (h * 32 / 100);
    }

    function rowAt(y as Lang.Number) as Lang.Number {
        var top = rowsTop(System.getDeviceSettings().screenHeight);
        for (var i = 0; i < 3; i++) {
            var y0 = top + (i * (ROW_H + ROW_GAP));
            if (y >= y0 && y < y0 + ROW_H) {
                return i;
            }
        }
        return -1;
    }

    // Vero se il dito ha centrato una riga; in quel caso la evidenzia.
    function pickRow(y as Lang.Number) as Lang.Boolean {
        var index = rowAt(y);
        if (index < 0) {
            return false;
        }
        mKind = index;
        return true;
    }

    function wrap(index as Lang.Number, size as Lang.Number) as Lang.Number {
        if (index < 0) {
            return size - 1;
        }
        if (index >= size) {
            return 0;
        }
        return index;
    }

    function buzz(strength as Lang.Number, ms as Lang.Number) as Void {
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(strength, ms)]);
        }
    }

    /* ==================== Disegno ==================== */

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        if (mClosed) {
            drawClosed(dc);
        } else if (mMode == MODE_WORK) {
            drawWork(dc);
        } else if (mMode == MODE_TYPE) {
            drawType(dc);
        } else if (mMode == MODE_REST) {
            drawRest(dc);
        } else if (mMode == MODE_SUMMARY) {
            drawSummary(dc);
        } else {
            drawIdle(dc);
        }
    }

    function drawIdle(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();

        header(dc, w, h, Ui.loadResource(Rez.Strings.Today), COLOR_DIM);
        drawNumber(dc, w, h, mReps, (mReps >= DAILY_GOAL) ? COLOR_VOLT : Graphics.COLOR_WHITE);
        drawGoalBar(dc, w, h * 66 / 100);

        dc.setColor(COLOR_DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(56, h * 71 / 100, Graphics.FONT_XTINY,
                    Ui.loadResource(Rez.Strings.Goal) + " " + DAILY_GOAL.toString(),
                    Graphics.TEXT_JUSTIFY_LEFT);
        dc.drawText(w - 56, h * 71 / 100, Graphics.FONT_XTINY,
                    (mReps == 0) ? "" : breakdown(), Graphics.TEXT_JUSTIFY_RIGHT);

        footer(dc, w, h, Ui.loadResource(Rez.Strings.StartHint));
    }

        function drawClosed(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();

        header(dc, w, h, Ui.loadResource(Rez.Strings.SavedLabel), COLOR_VOLT);
        drawNumber(dc, w, h, mReps, Graphics.COLOR_WHITE);
        centerText(dc, w, h * 66 / 100, Ui.loadResource(Rez.Strings.SavedHint), COLOR_DIM);
    }

    function drawWork(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();

        header(dc, w, h, Ui.loadResource(Rez.Strings.WorkLabel), COLOR_VOLT);
        drawNumber(dc, w, h, mSet, Graphics.COLOR_WHITE);
        drawChips(dc, w, h);
        footer(dc, w, h, Ui.loadResource(Rez.Strings.WorkHint));
    }

    function drawRest(dc as Graphics.Dc) as Void {        var w = dc.getWidth();
        var h = dc.getHeight();

        header(dc, w, h, Ui.loadResource(Rez.Strings.RestLabel), COLOR_VOLT);
        drawTextNumber(dc, w, h, clock(mRestStart), Graphics.FONT_NUMBER_MEDIUM, Graphics.COLOR_WHITE);

        dc.setColor(COLOR_DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, h * 62 / 100, Graphics.FONT_XTINY,
                    Ui.loadResource(Rez.Strings.Today) + " " + mReps.toString(),
                    Graphics.TEXT_JUSTIFY_CENTER);
        footer(dc, w, h, Ui.loadResource(Rez.Strings.RestHint));
    }

    function drawType(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();

        header(dc, w, h, Ui.loadResource(Rez.Strings.RestLabel), COLOR_VOLT);
        centerText(dc, w, h * 16 / 100, Ui.loadResource(Rez.Strings.TypeQuestion), Graphics.COLOR_WHITE);
        centerText(dc, w, h * 23 / 100,
                   mSet.toString() + " " + Ui.loadResource(Rez.Strings.SetLabel) + "  " + clock(mRestStart),
                   COLOR_DIM);
        drawTypeRows(dc, w, h);
        footer(dc, w, h, Ui.loadResource(Rez.Strings.TypeHint));
    }

    function drawSummary(dc as Graphics.Dc) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();

        header(dc, w, h, Ui.loadResource(Rez.Strings.SummaryLabel), COLOR_VOLT);
        var meta = Ui.loadResource(Rez.Strings.Today) + " " + mReps.toString()
                 + "   " + mSets.toString() + " " + Ui.loadResource(Rez.Strings.SetLabel)
                 + "   " + clock(mStartAt);

        if (mSet > 0) {
            // C'è una ripetuta non ancora classificata: si sceglie qui, prima di salvare.
            centerText(dc, w, h * 18 / 100, meta, COLOR_DIM);
            centerText(dc, w, h * 26 / 100,
                       mSet.toString() + " " + Ui.loadResource(Rez.Strings.PendingType),
                       Graphics.COLOR_WHITE);
            drawTypeRows(dc, w, h);
            footer(dc, w, h, Ui.loadResource(Rez.Strings.TypeHintSave));
            return;
        }

        drawNumber(dc, w, h, mReps, (mReps >= DAILY_GOAL) ? COLOR_VOLT : Graphics.COLOR_WHITE);
        centerText(dc, w, h * 62 / 100, meta, COLOR_DIM);
        centerText(dc, w, h * 69 / 100, breakdown(), COLOR_DIM);
        centerText(dc, w, h * 76 / 100,
                   Ui.loadResource(Rez.Strings.RestLabel) + " " + duration(restTotal()), COLOR_DIM);
        footer(dc, w, h, Ui.loadResource(Rez.Strings.SummaryHint));
    }

    /* ==================== Pezzi di grafica ==================== */

    // Etichetta di fase in una pillola in alto.
    function header(dc as Graphics.Dc, w as Lang.Number, h as Lang.Number,
                    text as Lang.String, accent as Lang.Number) as Void {
        var pillH = 26;
        var pillW = dc.getTextWidthInPixels(text, Graphics.FONT_XTINY) + 30;
        var y = h * 7 / 100;

        dc.setColor(COLOR_TRACK, COLOR_TRACK);
        dc.fillRoundedRectangle((w - pillW) / 2, y, pillW, pillH, pillH / 2);

        var th = dc.getFontHeight(Graphics.FONT_XTINY);
        dc.setColor(accent, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, y + ((pillH - th) / 2), Graphics.FONT_XTINY, text,
                    Graphics.TEXT_JUSTIFY_CENTER);
    }

    function footer(dc as Graphics.Dc, w as Lang.Number, h as Lang.Number, text as Lang.String) as Void {
        var y = h * 82 / 100;
        dc.setColor(COLOR_TRACK, COLOR_TRACK);
        dc.fillRectangle(56, y, w - 112, 1);
        dc.setColor(COLOR_DIM, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, y + 13, Graphics.FONT_XTINY, text, Graphics.TEXT_JUSTIFY_CENTER);
    }

    function centerText(dc as Graphics.Dc, w as Lang.Number, y as Lang.Number,
                        text as Lang.String, color as Lang.Number) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, y, Graphics.FONT_XTINY, text, Graphics.TEXT_JUSTIFY_CENTER);
    }

    // Quattro pillole: +1 +5 +10 +20, quella attiva piena in volt.
    function drawChips(dc as Graphics.Dc, w as Lang.Number, h as Lang.Number) as Void {
        var chipW = 54;
        var gap = 9;
        var total = (STEPS.size() * chipW) + ((STEPS.size() - 1) * gap);
        var x = (w - total) / 2;
        var y = h * 66 / 100;
        var chipH = 34;
        var th = dc.getFontHeight(Graphics.FONT_XTINY);

        for (var i = 0; i < STEPS.size(); i++) {
            var active = (i == mStep);
            dc.setColor(active ? COLOR_VOLT : COLOR_TRACK, active ? COLOR_VOLT : COLOR_TRACK);
            dc.fillRoundedRectangle(x, y, chipW, chipH, chipH / 2);
            dc.setColor(active ? Graphics.COLOR_BLACK : COLOR_DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(x + (chipW / 2), y + ((chipH - th) / 2), Graphics.FONT_XTINY,
                        ((STEPS[i] > 0) ? "+" : "") + STEPS[i].toString(),
                        Graphics.TEXT_JUSTIFY_CENTER);
            x += chipW + gap;
        }
    }

    // Tre righe per il tipo: quella scelta è piena in volt.
    function drawTypeRows(dc as Graphics.Dc, w as Lang.Number, h as Lang.Number) as Void {
        var side = 48;
        var th = dc.getFontHeight(Graphics.FONT_SMALL);
        var y = rowsTop(h);

        for (var i = 0; i < 3; i++) {
            var active = (i == mKind);
            dc.setColor(active ? COLOR_VOLT : COLOR_TRACK, active ? COLOR_VOLT : COLOR_TRACK);
            dc.fillRoundedRectangle(side, y, w - (side * 2), ROW_H, 12);
            dc.setColor(active ? Graphics.COLOR_BLACK : COLOR_DIM, Graphics.COLOR_TRANSPARENT);
            dc.drawText(w / 2, y + ((ROW_H - th) / 2), Graphics.FONT_SMALL, kindName(i),
                        Graphics.TEXT_JUSTIFY_CENTER);
            y += ROW_H + ROW_GAP;
        }
    }

    function drawNumber(dc as Graphics.Dc, w as Lang.Number, h as Lang.Number,
                        value as Lang.Number, color as Lang.Number) as Void {
        var font = (value < 1000) ? Graphics.FONT_NUMBER_THAI_HOT : Graphics.FONT_NUMBER_HOT;
        drawTextNumber(dc, w, h, value.toString(), font, color);
    }

    function drawTextNumber(dc as Graphics.Dc, w as Lang.Number, h as Lang.Number,
                            text as Lang.String, font as Graphics.FontType, color as Lang.Number) as Void {
        var textHeight = dc.getFontHeight(font);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, (h / 2) - (textHeight / 2), font, text, Graphics.TEXT_JUSTIFY_CENTER);
    }

    function drawGoalBar(dc as Graphics.Dc, w as Lang.Number, y as Lang.Number) as Void {
        var barX = 56;
        var barW = w - (barX * 2);
        var ratio = (mReps >= DAILY_GOAL) ? 1.0 : mReps.toFloat() / DAILY_GOAL;

        dc.setColor(COLOR_TRACK, COLOR_TRACK);
        dc.fillRectangle(barX, y, barW, 4);
        if (ratio > 0) {
            dc.setColor(COLOR_VOLT, COLOR_VOLT);
            dc.fillRectangle(barX, y, (barW * ratio).toNumber(), 4);
        }
    }
}
