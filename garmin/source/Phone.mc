using Toybox.Activity;
using Toybox.ActivityRecording;
using Toybox.Lang;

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

    function save() as Void {
        var session = mSession;
        mSession = null;
        if (session == null) {
            return;
        }
        session.stop();
        session.save();
    }

    function startSession() as Void {
        // null se il device non registra FIT o se un'attività è già in corso.
        var session = ActivityRecording.createSession({
            :name => "Flessioni",
            :sport => Activity.SPORT_TRAINING,
            :subSport => Activity.SUB_SPORT_STRENGTH_TRAINING
        });
        if (session != null) {
            session.start();
            mSession = session;
        }
    }
}
