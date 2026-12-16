/* ==================== Sincronizzazione cloud (Neon) ==================== */
/* I dati restano prima sul telefono (offline-first). In background il sito li
   confronta con /api/workouts: scarica dal cloud i giorni mancanti e carica i
   propri. Così il widget delle streak legge gli stessi giorni dal server. */
(function () {
  if (typeof window === 'undefined' || typeof db === 'undefined') return;

  var DEL_KEY = 'pushup-cloud-deleted-v1';
  var WIPE_KEY = 'pushup-cloud-wipe-v1';
  var applyingCloud = false;
  var wiping = false;
  var busy = false;
  var again = false;
  var timer = 0;
  var retryTimer = 0;

  function readList() {
    try {
      var v = JSON.parse(localStorage.getItem(DEL_KEY) || '[]');
      return Array.isArray(v) ? v.filter(function (x) { return /^\d{4}-\d{2}-\d{2}$/.test(x); }) : [];
    } catch (e) { return []; }
  }
  function writeList(a) {
    try {
      if (a.length) localStorage.setItem(DEL_KEY, JSON.stringify(a));
      else localStorage.removeItem(DEL_KEY);
    } catch (e) {}
  }
  function addDel(d) {
    var a = readList();
    if (d && a.indexOf(d) < 0) { a.push(d); writeList(a); }
  }
  function rmDel(d) { writeList(readList().filter(function (x) { return x !== d; })); }

  async function getCloud() {
    try {
      var r = await fetch('/api/workouts', { cache: 'no-store' });
      if (!r.ok) return null;
      var j = await r.json();
      return j && typeof j === 'object' && !Array.isArray(j) ? j : null;
    } catch (e) { return null; }
  }
  function normEntry(src) {
    var out = empty();
    T.forEach(function (t) {
      var k = t[0];
      var a = Array.isArray(src && src[k]) ? src[k] : [];
      out[k] = a.map(function (v) { return parseInt(v) || 0; }).filter(function (v) { return v > 0; });
    });
    return out;
  }
  function sameEntry(a, b) {
    return JSON.stringify(normEntry(a)) === JSON.stringify(normEntry(b));
  }
  async function delCloud(d) {
    try {
      var r = await fetch('/api/workouts?date=' + encodeURIComponent(d), { method: 'DELETE' });
      return r.ok;
    } catch (e) { return false; }
  }
  async function postCloud(d, entry) {
    try {
      var r = await fetch('/api/workouts', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ date: d, entry: normEntry(entry) })
      });
      return r.ok;
    } catch (e) { return false; }
  }

  async function sync(opts) {
    if (busy) { again = true; return; }
    busy = true;
    try {
      /* 1. Cancellazioni in sospeso (giorni eliminati dal telefono). */
      var dels = readList();
      for (var i = 0; i < dels.length; i++) {
        if (await delCloud(dels[i])) rmDel(dels[i]);
      }
      var cloud = await getCloud();
      if (!cloud) return;

      /* 2. Se il telefono ha cancellato tutto, svuota il cloud. */
      if (localStorage.getItem(WIPE_KEY) === '1') {
        var keys = Object.keys(cloud);
        for (var j = 0; j < keys.length; j++) await delCloud(keys[j]);
        var still = await getCloud();
        if (still && Object.keys(still).length === 0) {
          try { localStorage.removeItem(WIPE_KEY); } catch (e) {}
          cloud = {};
        } else {
          return;
        }
      }

      /* 3. All'avvio: scarica dal cloud i giorni che il telefono non ha. */
      var pendingDel = {};
      readList().forEach(function (d) { pendingDel[d] = true; });
      if (opts && opts.merge) {
        var changed = false;
        Object.keys(cloud).forEach(function (d) {
          if (!/^\d{4}-\d{2}-\d{2}$/.test(d) || db[d] || pendingDel[d]) return;
          var e = normEntry(cloud[d]);
          if (dayTot(e) > 0) { db[d] = e; changed = true; }
        });
        if (changed) {
          applyingCloud = true;
          try {
            persist();
            syncSessions();
            if (!dirty()) draft = clone(db[date] || empty());
            render();
          } finally {
            applyingCloud = false;
          }
        }
      }

      /* 4. Carica sul cloud i giorni del telefono diversi da quelli online.
         Prima i più recenti e 4 alla volta: oggi e ieri arrivano subito anche
         se chiudi l'app dopo pochi secondi. */
      var localDays = Object.keys(db)
        .filter(function (d) {
          return /^\d{4}-\d{2}-\d{2}$/.test(d) && !pendingDel[d]
            && dayTot(db[d]) > 0 && !sameEntry(db[d], cloud[d]);
        })
        .sort()
        .reverse();
      var failed = 0;
      var next = 0;
      async function uploadWorker() {
        while (next < localDays.length) {
          var day = localDays[next++];
          if (!(await postCloud(day, db[day]))) failed++;
        }
      }
      var workers = [];
      var count = Math.min(4, localDays.length);
      for (var w = 0; w < count; w++) workers.push(uploadWorker());
      await Promise.all(workers);
      if (failed > 0) retrySoon();
    } finally {
      busy = false;
      if (again) { again = false; schedule({}); }
    }
  }

  function schedule(opts) {
    if (timer) clearTimeout(timer);
    timer = setTimeout(function () { timer = 0; sync(opts || {}); }, 500);
  }

  function retrySoon() {
    if (retryTimer) return;
    retryTimer = setTimeout(function () { retryTimer = 0; sync({}); }, 5000);
  }

  /* Ogni salvataggio (anche import/ripristino) passa da persist(). */
  var origPersist = window.persist;
  if (typeof origPersist === 'function') {
    window.persist = function () {
      var ok = origPersist.apply(this, arguments);
      if (ok && !applyingCloud && !wiping) schedule({});
      return ok;
    };
  }

  /* Eliminazione di un giorno: segna la cancellazione anche sul cloud. */
  var origDelDay = window.delDay;
  if (typeof origDelDay === 'function') {
    window.delDay = function (d) {
      var had = !!(db && db[d]);
      var r = origDelDay.apply(this, arguments);
      if (had && db && !db[d]) { addDel(d); schedule({}); }
      return r;
    };
  }

  /* Cancella tutti i dati: svuota anche il cloud, senza farli tornare. */
  var origWipeAll = window.wipeAll;
  if (typeof origWipeAll === 'function') {
    window.wipeAll = function () {
      wiping = true;
      try {
        var r = origWipeAll.apply(this, arguments);
        try { localStorage.setItem(WIPE_KEY, '1'); } catch (e) {}
        return r;
      } finally {
        wiping = false;
        schedule({});
      }
    };
  }

  /* All'avvio e quando torna la connessione o la pagina: allinea di nuovo. */
  if (typeof window.addEventListener === 'function') {
    window.addEventListener('online', function () { schedule({ merge: true }); });
  }
  if (typeof document !== 'undefined' && document.addEventListener) {
    document.addEventListener('visibilitychange', function () {
      if (!document.hidden) schedule({ merge: true });
    });
  }
  schedule({ merge: true });
})();
