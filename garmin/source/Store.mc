using Toybox.Lang;
using Toybox.Application.Storage;
using Toybox.Time;
using Toybox.Time.Gregorian;

// Persistenza: un contatore per tipo (chiavi da max 8 caratteri) più il giorno.
// Le flessioni si sommano al totale solo quando il tipo è stato scelto a fine serie.
module Store {

    const KINDS = ["wide", "close", "diam"];

    function todayKey() as Lang.String {
        var info = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        return info.year.toString() + "-" + info.month.format("%02d") + "-" + info.day.format("%02d");
    }

    function count(kind as Lang.String) as Lang.Number {
        if (Storage.getValue("day") != todayKey()) {
            return 0;
        }
        var value = Storage.getValue(kind) as Lang.Number;
        return (value == null) ? 0 : value;
    }

    function reps() as Lang.Number {
        var total = 0;
        for (var i = 0; i < KINDS.size(); i++) {
            total += count(KINDS[i]);
        }
        return total;
    }

    // Al cambio di giorno azzera i tre contatori, poi somma la serie al suo tipo.
    function add(kind as Lang.String, n as Lang.Number) as Void {
        if (Storage.getValue("day") != todayKey()) {
            Storage.setValue("day", todayKey());
            for (var i = 0; i < KINDS.size(); i++) {
                Storage.setValue(KINDS[i], 0);
            }
        }
        Storage.setValue(kind, count(kind) + n);
    }
}
