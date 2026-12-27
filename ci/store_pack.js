// Gathers everything for Google Play in one folder: node ci/store_pack.js <target folder> <build number>
// Build first: flutter build appbundle --release --target-platform android-arm,android-arm64 --build-name=<x.y.z> --build-number=<n>
const fs = require('fs'), path = require('path');
const [out, build, name = '1.0.0'] = process.argv.slice(2);
const root = path.join(__dirname, '..'), store = path.join(root, 'store');
const md = fs.readFileSync(path.join(store, 'listing.md'), 'utf8').replace(/\r/g, '');
const part = (from, to) => md.split(from)[1].split(to)[0].trim();
const he = part('**תיאור מלא:**', '\n## English'), en = part('**Full description:**', '\n## ');
for (const t of [he, en]) if ([...t].length > 4000) throw Error('description too long');
const esc = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');
const page = fs.readFileSync(path.join(store, 'guide.html'), 'utf8').replace('@@EN@@', () => esc(en)).replace('@@HE@@', () => esc(he))
  .replace(/laser-live-[\d.]+-\d+\.aab/g, `laser-live-${name}-${build}.aab`);
fs.mkdirSync(path.join(out, 'תמונות'), { recursive: true });
fs.writeFileSync(path.join(out, 'התחילו כאן.html'), page);
fs.cpSync(path.join(store, 'graphics'), path.join(out, 'תמונות'), { recursive: true });
fs.copyFileSync(path.join(root, 'build/app/outputs/bundle/release/app-release.aab'), path.join(out, `laser-live-${name}-${build}.aab`));
console.log([...he].length, [...en].length, fs.readdirSync(out));
