using Toybox.Activity;
using Toybox.ActivityRecording;
using Toybox.FitContributor;
using Toybox.Lang;
using Toybox.System as Sys;

// Collegamento con l'app del telefono: la sessione registrata dal watch viene
// sincronizzata da Garmin Connect come allenamento forza e porta con sé, come
// dato di riepilogo, il numero di flessioni fatte nell'allenamento.
// Parte col primo tap e viene salvata quando chiudi l'allenamento (o esci dall'app).
// Ogni cambio di fase aggiunge un giro, quindi N giri = N ripetute + N recuperi.
module Phone {

    // Primo campo aggiunto dall'app: l'id deve solo essere unico per messaggio.
    const REPS_FIELD_ID = 0;

    var mSession as ActivityRecording.Session? = null;
    // Campo developer agganciato al messaggio di sessione: Garmin Connect lo
    // mostra come informazione di riepilogo dell'attività.
    var mRepsField as FitContributor.Field? = null;
    // Ultimo totale di oggi comunicato dall'app: è il numero che finisce nel FIT,
    // anche quando la sessione la chiude il sistema (onStop).
    var mTotal as Lang.Number = 0;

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

    // Totale di oggi aggiornato dall'app: aggiorna anche il campo FIT, così il
    // numero è già dentro la sessione qualunque cosa la chiuda.
    function total(reps as Lang.Number) as Void {
        mTotal = reps;
        setReps(reps);
    }

    // Ferma e scrive il FIT, dopo averci messo dentro il totale di flessioni.
    // Torna true solo se la scrittura è stata accettata: se torna false
    // l'attività non arriverà su Garmin Connect.
    function save() as Lang.Boolean {
        var session = mSession;
        mSession = null;
        if (session == null) {
            return false;
        }
        var reps = mTotal;
        setReps(reps);   // il messaggio di sessione si scrive alla fine: l'ultimo valore vince
        try {
            session.stop();
            var saved = session.save();
            mRepsField = null;
            Sys.println("Flessioni: save=" + saved.toString() + " reps=" + reps.toString());
            return saved;
        } catch (e) {
            mRepsField = null;
            Sys.println("Flessioni: errore salvataggio " + e.toString());
            return false;
        }
    }

    function setReps(reps as Lang.Number) as Void {
        var field = mRepsField;
        if (field == null) {
            return;
        }
        try {
            field.setData(reps);
        } catch (e) {
            Sys.println("Flessioni: campo reps " + e.toString());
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
        createRepsField(session);
        Sys.println("Flessioni: sessione FIT avviata");
    }

    // Il campo è in più: se il device o il permesso non lo accettano, la
    // sessione si registra e si salva lo stesso, solo senza il numero.
    function createRepsField(session as ActivityRecording.Session) as Void {
        try {
            var field = session.createField("Flessioni", REPS_FIELD_ID, FitContributor.DATA_TYPE_UINT32, {
                :mesgType => FitContributor.MESG_TYPE_SESSION,
                :units => "reps"
            });
            mRepsField = field;
            field.setData(0);
            Sys.println("Flessioni: campo FIT reps creato");
        } catch (e) {
            mRepsField = null;
            Sys.println("Flessioni: campo FIT reps non creato " + e.toString());
        }
    }
}
