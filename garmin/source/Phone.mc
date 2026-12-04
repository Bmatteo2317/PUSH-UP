using Toybox.Activity;
using Toybox.ActivityRecording;
using Toybox.FitContributor;
using Toybox.Lang;
using Toybox.System as Sys;

// Collegamento con l'app del telefono: la sessione registrata dal watch viene
// sincronizzata da Garmin Connect come allenamento forza e porta con sé, come
// dati di riepilogo, le flessioni dell'allenamento, quante serie e quanto recupero.
// Parte col primo tap e viene salvata quando chiudi l'allenamento (o esci dall'app).
// Ogni cambio di fase aggiunge un giro, quindi N giri = N ripetute + N recuperi.
module Phone {

    // Un id per campo, unico dentro il messaggio di sessione.
    const REPS_FIELD_ID = 0;
    const SETS_FIELD_ID = 1;
    const REST_FIELD_ID = 2;

    var mSession as ActivityRecording.Session? = null;
    // Campi developer agganciati al messaggio di sessione: Garmin Connect li
    // mostra come informazioni di riepilogo dell'attività.
    var mRepsField as FitContributor.Field? = null;
    var mSetsField as FitContributor.Field? = null;
    var mRestField as FitContributor.Field? = null;

    // Ultimo riepilogo comunicato dall'app: è quello che finisce nel FIT, anche
    // quando la sessione la chiude il sistema (onStop).
    var mReps as Lang.Number = 0;
    var mSets as Lang.Number = 0;
    var mRest as Lang.Number = 0;

    function begin() as Void {
        if (mSession == null) {
            startSession();
        }
    }

    function lap() as Void {
        begin();
        var session = mSession;
        if (session != null) {
            session.addLap();
        }
    }

    // Riepilogo dell'allenamento: flessioni, serie e secondi di recupero.
    // I campi FIT si aggiornano subito, così i numeri sono già dentro la
    // sessione qualunque cosa la chiuda.
    function summary(reps as Lang.Number, sets as Lang.Number, rest as Lang.Number) as Void {
        mReps = reps;
        mSets = sets;
        mRest = rest;
        writeFields();
    }

    // Ferma e scrive il FIT, dopo averci rimesso dentro l'ultimo riepilogo.
    // Torna true solo se la scrittura è stata accettata: se torna false
    // l'attività non arriverà su Garmin Connect.
    function save() as Lang.Boolean {
        var session = mSession;
        mSession = null;
        if (session == null) {
            return false;
        }
        writeFields();   // il messaggio di sessione si scrive alla fine: l'ultimo valore vince
        try {
            session.stop();
            var saved = session.save();
            mRepsField = null;
            mSetsField = null;
            mRestField = null;
            Sys.println("Flessioni: save=" + saved.toString()
                        + " reps=" + mReps.toString()
                        + " serie=" + mSets.toString()
                        + " recupero=" + mRest.toString());
            return saved;
        } catch (e) {
            mRepsField = null;
            mSetsField = null;
            mRestField = null;
            Sys.println("Flessioni: errore salvataggio " + e.toString());
            return false;
        }
    }

    function writeFields() as Void {
        put(mRepsField, mReps, "reps");
        put(mSetsField, mSets, "serie");
        put(mRestField, mRest, "recupero");
    }

    function put(field as FitContributor.Field?, value as Lang.Number, what as Lang.String) as Void {
        if (field == null) {
            return;
        }
        try {
            field.setData(value);
        } catch (e) {
            Sys.println("Flessioni: campo " + what + " " + e.toString());
        }
    }

    function startSession() as Void {
        try {
            beginSession();
        } catch (e) {
            Sys.println("Flessioni: createSession " + e.toString());
        }
    }

    function beginSession() as Void {
        var session = ActivityRecording.createSession({
            :name => "Flessioni",
            :sport => Activity.SPORT_TRAINING,
            :subSport => Activity.SUB_SPORT_STRENGTH_TRAINING
        });

        session.start();
        mSession = session;
        createFields(session);
        Sys.println("Flessioni: sessione FIT avviata");
    }

    // I campi sono in più: se il device o il permesso non li accetta, la
    // sessione si registra e si salva lo stesso, solo senza i numeri.
    function createFields(session as ActivityRecording.Session) as Void {
        mRepsField = addField(session, "Flessioni", REPS_FIELD_ID, "reps", 0);
        mSetsField = addField(session, "Serie", SETS_FIELD_ID, "serie", 0);
        mRestField = addField(session, "Recupero", REST_FIELD_ID, "s", 0);
    }

    function addField(session as ActivityRecording.Session, name as Lang.String,
                      id as Lang.Number, units as Lang.String,
                      initial as Lang.Number) as FitContributor.Field? {
        try {
            var field = session.createField(name, id, FitContributor.DATA_TYPE_UINT32, {
                :mesgType => FitContributor.MESG_TYPE_SESSION,
                :units => units
            });
            field.setData(initial);
            Sys.println("Flessioni: campo FIT " + name + " creato");
            return field;
        } catch (e) {
            Sys.println("Flessioni: campo FIT " + name + " non creato " + e.toString());
            return null;
        }
    }
}
