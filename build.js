// Build statica per Vercel: prepara dist/ con index.html + cloud-sync.js.
// Vercel serve dist/ come sito e le funzioni in api/ restano dove sono.
const fs = require('fs');
const path = require('path');

const root = __dirname;
const out = path.join(root, 'dist');

fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(out, { recursive: true });

for (const f of ['manifest.json', 'cloud-sync.js', 'icon.svg', 'icon-192.png', 'icon-512.png', 'apple-touch-icon.png']) {
  fs.copyFileSync(path.join(root, f), path.join(out, f));
}
fs.cpSync(path.join(root, 'fonts'), path.join(out, 'fonts'), { recursive: true });

let html = fs.readFileSync(path.join(root, 'index.html'), 'utf8');
if (!html.includes('/cloud-sync.js')) {
  html = html.replace('</body>', '<script src="/cloud-sync.js" defer></script>\n</body>');
}
fs.writeFileSync(path.join(out, 'index.html'), html);

console.log('dist pronto:', fs.statSync(path.join(out, 'index.html')).size, 'byte');
