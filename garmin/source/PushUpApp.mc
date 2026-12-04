using Toybox.Application as App;
using Toybox.Lang;
using Toybox.WatchUi as Ui;

// Unica schermata: il contatore di flessioni di oggi.
class PushUpApp extends App.AppBase {

    function initialize() {
        App.AppBase.initialize();
    }

    function getInitialView() {
        var view = new PushUpView();
        return [view, new PushUpDelegate(view)];
    }

    // All'uscita la sessione FIT viene salvata (Garmin Connect) e si tenta l'ultimo
    // invio al sito: se il telefono non c'è, resta da mandare alla riapertura.
    function onStop(state as Lang.Dictionary?) as Void {
        Phone.save();   // il numero di flessioni lo ha già messo la schermata
        Web.rep(Store.reps());
        App.AppBase.onStop(state);
    }
}
