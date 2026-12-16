// Home (/) servita da questa funzione: è index.html con in più lo script
// /cloud-sync.js, che tiene allineati i giorni del telefono con /api/workouts.
// index.html resta invariato; vercel.json include il file in questa funzione
// e riscrive "/" qui.
const fs = require('fs');
const path = require('path');

let cached = null;

function page() {
  if (cached !== null) return cached;
  try {
    const file = path.join(process.cwd(), 'index.html');
    const html = fs.readFileSync(file, 'utf8');
    cached = html.includes('/cloud-sync.js')
      ? html
      : html.replace('</body>', '<script src="/cloud-sync.js" defer></script>\n</body>');
  } catch (e) {
    console.error('[api/page] index.html', e);
    cached = '';
  }
  return cached;
}

module.exports = async function handler(req, res) {
  const html = page();
  if (!html) {
    // Se index.html non è nel bundle, la Home resta raggiungibile senza sync.
    res.statusCode = 302;
    res.setHeader('Location', '/index.html');
    res.end();
    return;
  }
  res.statusCode = 200;
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Cache-Control', 'public, max-age=0, must-revalidate');
  res.end(html);
};
