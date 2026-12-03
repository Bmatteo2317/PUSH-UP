using Toybox.Lang;
using Toybox.WatchUi as Ui;

// Input del Venu 4 (dal simulator.json del device):
//   tap sullo schermo              → onSelect → onTap
//   tasto in alto a destra (enter) → onSelect → onKey(KEY_ENTER)
//   tasto in basso a destra (esc)  → onBack
//   swipe su / giù                 → onNextPage / onPreviousPage
//   swipe destra                   → onBack (come esc)
//
// onSelect non gestisce niente e restituisce false: il sistema allora inoltra lo
// stesso input a onKey (tasto) o a onTap (dito). È il modo documentato per
// distinguere il pulsante dal touch, che il Venu 4 mappa entrambi su onSelect.
class PushUpDelegate extends Ui.BehaviorDelegate {

    hidden var mView as PushUpView;

    function initialize(view as PushUpView) {
        Ui.BehaviorDelegate.initialize();
        mView = view;
    }

    function onSelect() as Lang.Boolean {
        return false;
    }

    // Il punto toccato serve a scegliere la riga giusta del tipo.
    function onTap(event as Ui.ClickEvent) as Lang.Boolean {
        var point = event.getCoordinates();
        mView.screenTap(point[0], point[1]);
        return true;
    }

    function onKey(event as Ui.KeyEvent) as Lang.Boolean {
        if (event.getKey() == Ui.KEY_ENTER) {
            mView.topButton();
            return true;
        }
        return false;
    }

    // Ad allenamento aperto il tasto sotto cambia fase; da fermo esce dall'app come sempre.
    function onBack() as Lang.Boolean {
        if (mView.isActive()) {
            mView.bottomButton();
            return true;
        }
        return false;
    }

    function onNextPage() as Lang.Boolean {
        mView.swipe(true);
        return true;
    }

    function onPreviousPage() as Lang.Boolean {
        mView.swipe(false);
        return true;
    }
}
