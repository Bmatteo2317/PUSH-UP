// Costruttore FIT minimale per un allenamento di flessioni.
//
// Garmin Connect e Strava mostrano esercizi, serie, ripetute e muscle map solo
// leggendo i messaggi FIT `set` (global message 225): categoria esercizio,
// ripetute, durata, inizio. Connect IQ non li sa scrivere, quindi li costruisce
// qui il sito a partire dalle serie arrivate dal watch.
//
// Il file generato contiene: file_id, event (timer start), due record,
// una serie "active" (PUSH_UP) e una "rest" per ogni serie, event (timer
// stop_all), lap, session (sport training / sub_sport strength_training),
// activity. Niente GPS: Strava accetta file FIT senza trackpoint quando
// contengono messaggi set (docs/uploads).
//
// Riferimenti numerici presi dal profilo FIT SDK (fit_example.h):
//   file type activity = 4, sport training = 10, sub_sport strength_training = 20,
//   event timer = 0 / session = 8 / lap = 9 / activity = 26,
//   event_type start = 0 / stop = 1 / stop_all = 4,
//   set_type rest = 0 / active = 1,
//   exercise_category push_up = 22, push_up_exercise_name push_up = 77.

const FIT_EPOCH_OFFSET = 631065600; // secondi tra 1970-01-01 e 1989-12-31 (epoca FIT)

const FILE_TYPE_ACTIVITY = 4;
const MANUFACTURER_DEVELOPMENT = 255;
const SPORT_TRAINING = 10;
const SUB_SPORT_STRENGTH_TRAINING = 20;
const EVENT_TIMER = 0;
const EVENT_SESSION = 8;
const EVENT_LAP = 9;
const EVENT_ACTIVITY = 26;
const EVENT_TYPE_START = 0;
const EVENT_TYPE_STOP = 1;
const EVENT_TYPE_STOP_ALL = 4;
const SET_TYPE_REST = 0;
const SET_TYPE_ACTIVE = 1;
const EXERCISE_CATEGORY_PUSH_UP = 22;
const PUSH_UP_SUBTYPE_PUSH_UP = 77;

// Byte di base type del protocollo FIT.
const BASE_TYPE = { enum: 0x00, uint8: 0x02, uint16: 0x84, uint32: 0x86 };
const TYPE_SIZE = { enum: 1, uint8: 1, uint16: 2, uint32: 4 };

const CRC_TABLE = (() => {
  const table = new Uint16Array(256);
  for (let i = 0; i < 256; i++) {
    let crc = i;
    for (let bit = 0; bit < 8; bit++) {
      crc = (crc & 1) ? ((crc >>> 1) ^ 0xa001) : (crc >>> 1);
    }
    table[i] = crc;
  }
  return table;
})();

function crc16(buf) {
  let crc = 0;
  for (let i = 0; i < buf.length; i++) {
    crc = (crc >>> 8) ^ CRC_TABLE[(crc ^ buf[i]) & 0xff];
  }
  return crc & 0xffff;
}

function fitTime(unixSeconds) {
  return Math.floor(unixSeconds) - FIT_EPOCH_OFFSET;
}

function writeValue(buf, offset, type, value) {
  switch (type) {
    case 'enum':
    case 'uint8':
      buf.writeUInt8(value & 0xff, offset);
      return 1;
    case 'uint16':
      buf.writeUInt16LE(value & 0xffff, offset);
      return 2;
    case 'uint32':
      buf.writeUInt32LE(value >>> 0, offset);
      return 4;
    default:
      throw new Error('tipo FIT non gestito: ' + type);
  }
}

// Un messaggio FIT per definizione: niente riuso dei local type, il file resta
// piccolo lo stesso e non si rischia di disallineare le definizioni.
class FitBuilder {
  constructor() {
    this.parts = [];
  }

  message(globalNum, fields) {
    const sorted = fields.slice().sort((a, b) => a.num - b.num);

    const def = Buffer.alloc(6 + sorted.length * 3);
    def[0] = 0x40; // definition message, local type 0
    def[1] = 0;    // reserved
    def[2] = 0;    // little endian
    def.writeUInt16LE(globalNum, 3);
    def[5] = sorted.length;
    let d = 6;
    for (const f of sorted) {
      def[d++] = f.num;
      def[d++] = TYPE_SIZE[f.type];
      def[d++] = BASE_TYPE[f.type];
    }

    const size = sorted.reduce((sum, f) => sum + TYPE_SIZE[f.type], 0);
    const data = Buffer.alloc(1 + size);
    data[0] = 0x00; // data message, local type 0
    let p = 1;
    for (const f of sorted) {
      p += writeValue(data, p, f.type, f.value);
    }

    this.parts.push(def, data);
  }

  toBuffer() {
    const data = Buffer.concat(this.parts);

    const header = Buffer.alloc(14);
    header[0] = 14;            // dimensione header
    header[1] = 0x20;          // protocollo 2.0
    header.writeUInt16LE(2140, 2); // versione profilo (informativa)
    header.writeUInt32LE(data.length, 4);
    header.write('.FIT', 8, 'ascii');
    header.writeUInt16LE(crc16(header.subarray(0, 12)), 12);

    const body = Buffer.concat([header, data]);
    const crc = Buffer.alloc(2);
    crc.writeUInt16LE(crc16(body), 0);
    return Buffer.concat([body, crc]);
  }
}

// sets: [{ reps, work, rest }] con work e rest in secondi.
// start: secondi epoch dell'inizio dell'allenamento.
function buildStrengthFit({ start, sets }) {
  const t0 = fitTime(start || Date.now() / 1000);
  const created = t0;
  const fit = new FitBuilder();

  // file_id
  fit.message(0, [
    { num: 0, type: 'enum', value: FILE_TYPE_ACTIVITY },
    { num: 1, type: 'uint16', value: MANUFACTURER_DEVELOPMENT },
    { num: 3, type: 'uint32', value: 0x50555348 }, // serial_number stabile
    { num: 4, type: 'uint32', value: created },
  ]);

  // event: timer start
  fit.message(21, [
    { num: 0, type: 'enum', value: EVENT_TIMER },
    { num: 1, type: 'enum', value: EVENT_TYPE_START },
    { num: 4, type: 'uint8', value: 0 },
    { num: 253, type: 'uint32', value: t0 },
  ]);

  // record di apertura (obbligatorio per un file attività)
  fit.message(20, [{ num: 253, type: 'uint32', value: t0 }]);

  let cursor = t0;
  let index = 0;
  const list = Array.isArray(sets) ? sets : [];

  for (const set of list) {
    const reps = Math.round(Number(set.reps) || 0);
    const work = Math.max(1, Math.round(Number(set.work) || 0));
    const rest = Math.max(0, Math.round(Number(set.rest) || 0));
    if (reps <= 0) continue;

    // serie attiva: push-up
    fit.message(225, [
      { num: 0, type: 'uint32', value: work * 1000 },
      { num: 3, type: 'uint16', value: reps },
      { num: 5, type: 'uint8', value: SET_TYPE_ACTIVE },
      { num: 6, type: 'uint32', value: cursor },
      { num: 7, type: 'uint16', value: EXERCISE_CATEGORY_PUSH_UP },
      { num: 8, type: 'uint16', value: PUSH_UP_SUBTYPE_PUSH_UP },
      { num: 10, type: 'uint16', value: index++ },
      { num: 254, type: 'uint32', value: cursor + work },
    ]);
    cursor += work;

    // serie di recupero, senza categoria esercizio
    if (rest > 0) {
      fit.message(225, [
        { num: 0, type: 'uint32', value: rest * 1000 },
        { num: 5, type: 'uint8', value: SET_TYPE_REST },
        { num: 6, type: 'uint32', value: cursor },
        { num: 10, type: 'uint16', value: index++ },
        { num: 254, type: 'uint32', value: cursor + rest },
      ]);
      cursor += rest;
    }
  }

  const elapsed = cursor - t0;
  const elapsedMs = Math.max(1000, elapsed * 1000);

  // record di chiusura
  fit.message(20, [{ num: 253, type: 'uint32', value: cursor }]);

  // event: timer stop_all
  fit.message(21, [
    { num: 0, type: 'enum', value: EVENT_TIMER },
    { num: 1, type: 'enum', value: EVENT_TYPE_STOP_ALL },
    { num: 4, type: 'uint8', value: 0 },
    { num: 253, type: 'uint32', value: cursor },
  ]);

  // lap unico: tutta la sessione
  fit.message(19, [
    { num: 0, type: 'enum', value: EVENT_LAP },
    { num: 1, type: 'enum', value: EVENT_TYPE_STOP },
    { num: 2, type: 'uint32', value: t0 },
    { num: 7, type: 'uint32', value: elapsedMs },
    { num: 8, type: 'uint32', value: elapsedMs },
    { num: 253, type: 'uint32', value: cursor },
    { num: 254, type: 'uint16', value: 0 },
  ]);

  // session: allenamento forza
  fit.message(18, [
    { num: 0, type: 'enum', value: EVENT_SESSION },
    { num: 1, type: 'enum', value: EVENT_TYPE_STOP },
    { num: 2, type: 'uint32', value: t0 },
    { num: 5, type: 'enum', value: SPORT_TRAINING },
    { num: 6, type: 'enum', value: SUB_SPORT_STRENGTH_TRAINING },
    { num: 7, type: 'uint32', value: elapsedMs },
    { num: 8, type: 'uint32', value: elapsedMs },
    { num: 25, type: 'uint16', value: 0 },
    { num: 26, type: 'uint16', value: 1 },
    { num: 253, type: 'uint32', value: cursor },
    { num: 254, type: 'uint16', value: 0 },
  ]);

  // activity
  fit.message(34, [
    { num: 0, type: 'uint32', value: elapsedMs },
    { num: 1, type: 'uint16', value: 1 },
    { num: 2, type: 'enum', value: 0 }, // activity_type generic
    { num: 3, type: 'enum', value: EVENT_ACTIVITY },
    { num: 4, type: 'enum', value: EVENT_TYPE_STOP },
    { num: 253, type: 'uint32', value: cursor },
  ]);

  return fit.toBuffer();
}

module.exports = { buildStrengthFit };
