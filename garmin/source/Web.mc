using Toybox.Communications;
using Toybox.Lang;

// Secondo canale: le flessioni del giorno finiscono anche sul sito Push-Up Tracker.
// Si manda il TOTALE del giorno, non il singolo +1: l'endpoint fa upsert, quindi un
// invio ripetuto o in ritardo non conta doppio e non serve nessuna coda. La richiesta
// è asincrona, il conteggio non la aspetta; se il telefono non c'è il totale resta
// indietro e riparte alla flessione successiva, alla riapertura o all'uscita.
class Web {

    // Dominio del sito (senza slash finale). Finché resta il segnaposto l'invio è
    // spento e l'app usa solo Garmin Connect.
    // Esempio: "https://pushup-tracker.vercel.app/api/watch"
    static const API_URL = "https://TUO-APP.vercel.app/api/watch";

    static var sClient as Web? = null;

    var mBusy as Lang.Boolean = false;   // una sola richiesta in volo
    var mInFlight as Lang.Number = -1;   // totale spedito e non ancora confermato
    var mSynced as Lang.Number = -1;     // ultimo totale che il sito ha accettato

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

    // 200: il sito ha il totale. Qualsiasi altro esito (telefono assente, rete, 5xx)
    // lascia mSynced indietro: il prossimo rep riprova da solo.
    function onResponse(code as Lang.Number, data as Communications.ContentType or Null) as Void {
        if (code == 200) {
            mSynced = mInFlight;
        }
        mInFlight = -1;
        mBusy = false;
    }
}
