using Toybox.Communications;
using Toybox.Lang;

// Canali verso il sito Push-Up Tracker.
//
// 1) Totale del giorno -> POST /api/watch. Si manda il TOTALE, non il singolo
//    +1: l'endpoint fa upsert, quindi un invio ripetuto o in ritardo non conta
//    doppio. La richiesta è asincrona, il conteggio non la aspetta; se il
//    telefono non c'è il totale resta indietro e riparte al giro successivo.
//
// 2) Serie dell'allenamento -> POST /api/workout. Formato compatto
//    "ripetute:durata:recupero,..." (secondi). Serve al sito per costruire il
//    FIT con i messaggi `set` (esercizio Push-up) da importare in Garmin
//    Connect: è così che l'attività mostra esercizi e muscle map.
class Web {

    // Dominio del sito (senza slash finale). Finché resta il segnaposto l'invio è
    // spento e l'app usa solo Garmin Connect.
    // Esempio: "https://pushup-tracker.vercel.app/api/watch"
    static const API_URL = "https://TUO-APP.vercel.app/api/watch";
    static const WORKOUT_URL = "https://TUO-APP.vercel.app/api/workout";

    static var sClient as Web? = null;   // totale del giorno
    static var sWorkout as Web? = null;  // serie dell'allenamento

    // Totale del giorno
    var mBusy as Lang.Boolean = false;   // una sola richiesta in volo
    var mInFlight as Lang.Number = -1;   // totale spedito e non ancora confermato
    var mSynced as Lang.Number = -1;     // ultimo totale che il sito ha accettato

    // Serie dell'allenamento
    var mWorkBusy as Lang.Boolean = false;
    var mWorkInFlight as Lang.String = "";
    var mWorkSynced as Lang.String = "";

    // Da chiamare a ogni flessione (e alla riapertura / uscita dall'app).
    static function rep(total as Lang.Number) as Void {
        if (sClient == null && API_URL.find("TUO-APP") == null) {
            sClient = new Web();
        }
        var client = sClient;
        if (client != null) {
            client.push(total);
        }
    }

    // Da chiamare a ogni serie confermata, quando un recupero si chiude e
    // all'uscita: manda lo stato completo dell'allenamento.
    static function workout(date as Lang.String, sets as Lang.String,
                            reps as Lang.Number, rest as Lang.Number,
                            startAt as Lang.Number) as Void {
        if (sWorkout == null && WORKOUT_URL.find("TUO-APP") == null) {
            sWorkout = new Web();
        }
        var client = sWorkout;
        if (client != null) {
            client.pushWorkout(date, sets, reps, rest, startAt);
        }
    }

    function push(total as Lang.Number) as Void {
        if (mBusy || total == mSynced || (total == 0 && mSynced < 0)) {
            return;
        }

        mBusy = true;
        mInFlight = total;

        try {
            Communications.makeWebRequest(API_URL,
                { "date" => Store.todayKey(), "reps" => total },
                {
                    :method => Communications.HTTP_REQUEST_METHOD_POST,
                    :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON }
                },
                method(:onResponse));
        } catch (e) {
            mInFlight = -1;
            mBusy = false;
        }
    }

    function pushWorkout(date as Lang.String, sets as Lang.String,
                         reps as Lang.Number, rest as Lang.Number,
                         startAt as Lang.Number) as Void {
        if (mWorkBusy) {
            return;   // una richiesta alla volta: la prossima porta lo stato nuovo
        }
        var key = date + "|" + sets + "|" + reps.toString() + "|" + rest.toString()
                + "|" + startAt.toString();
        if (key.equals(mWorkSynced)) {
            return;
        }

        mWorkBusy = true;
        mWorkInFlight = key;

        try {
            Communications.makeWebRequest(WORKOUT_URL,
                {
                    "date" => date,
                    "sets" => sets,
                    "reps" => reps,
                    "rest" => rest,
                    "start" => startAt
                },
                {
                    :method => Communications.HTTP_REQUEST_METHOD_POST,
                    :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON }
                },
                method(:onWorkoutResponse));
        } catch (e) {
            mWorkInFlight = "";
            mWorkBusy = false;
        }
    }

    // 200: il sito ha il totale. Qualsiasi altro esito (telefono assente, rete, 5xx)
    // lascia mSynced indietro: la prossima flessione riprova da solo.
    function onResponse(code as Lang.Number, data as Communications.ContentType or Null) as Void {
        if (code == 200) {
            mSynced = mInFlight;
        }
        mInFlight = -1;
        mBusy = false;
    }

    function onWorkoutResponse(code as Lang.Number, data as Communications.ContentType or Null) as Void {
        if (code == 200) {
            mWorkSynced = mWorkInFlight;
        }
        mWorkInFlight = "";
        mWorkBusy = false;
    }
}
