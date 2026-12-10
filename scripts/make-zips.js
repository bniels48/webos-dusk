// Generates daemon/zips.txt (US ZIP -> lat lon) from the `zipcodes` npm package.
// usage: npm i zipcodes && node scripts/make-zips.js
const z = require('zipcodes'), fs = require('fs'), out = [];
for (const k of Object.keys(z.codes).sort()) {
  const r = z.codes[k];
  if (!/^\d{5}$/.test(k) || r.country !== 'US' || r.latitude == null) continue;
  out.push(k + ' ' + r.latitude.toFixed(2) + ' ' + r.longitude.toFixed(2));
}
fs.writeFileSync(__dirname + '/../daemon/zips.txt', out.join('\n') + '\n');
console.log(out.length + ' zips');
