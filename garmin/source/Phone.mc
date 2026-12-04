using Toybox.Activity;
using Toybox.ActivityRecording;
using Toybox.Lang;
using Toybox.System as Sys;

// Collegamento con l'app del telefono: la sessione registrata dal watch viene
// sincronizzata da Garmin Connect come allenamento forza.
// Parte col primo tap e viene salvata quando chiudi l'allenamento (o esci dall'app).
// Ogni cambio di fase aggiunge un giro, quindi N giri = N ripetute + N recuperi.
module Phone {

    var mSession as ActivityRecording.Session? = null;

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

    // Ferma e scrive il FIT. Torna true solo se la scrittura è stata accettata:
    // se torna false l'attività non arriverà su Garmin Connect.
    function save() as Lang.Boolean {
        var session = mSession;
        mSession = null;
        if (session == null) {
            return false;
        }
        try {
            session.stop();
            var saved = session.save();
            Sys.println("Flessioni: save=" + saved.toString());
            return saved;
        } catch (e) {
            Sys.println("Flessioni: errore salvataggio " + e.toString());
            return false;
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
        Sys.println("Flessioni: sessione FIT avviata");
    }
}
