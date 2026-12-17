// Writes the deploy config for the Worker that build.sh bundled:  node bundle-config.js <wrangler.json[c]> <outdir>
// The result, <outdir>/wrangler.json, is the project's own config with three changes: `main` is the bundled file
// (uploaded with --no-bundle, so the deploy job runs no build step of the pull request), the assets are the built site
// next to it (../site), and preview URLs are on unless the config turns them off. `build` is removed.
'use strict';
const fs = require('fs');
const path = require('path');

const [src, outdir] = process.argv.slice(2);
if (!src || !outdir) { console.error('usage: node bundle-config.js <wrangler.json[c]> <outdir>'); process.exit(2); }

// JSONC → JSON: drop // and /* */ comments and trailing commas, leaving strings ("https://...") alone
function parseJsonc(text) {
  let out = '', i = 0, inStr = false;
  while (i < text.length) {
    const c = text[i], n = text[i + 1];
    if (inStr) {
      out += c;
      if (c === '\\') { out += n; i += 2; continue; }
      if (c === '"') inStr = false;
      i++;
    } else if (c === '"') { inStr = true; out += c; i++; }
    else if (c === '/' && n === '/') { while (i < text.length && text[i] !== '\n') i++; }
    else if (c === '/' && n === '*') { i = text.indexOf('*/', i + 2); if (i < 0) break; i += 2; }
    else { out += c; i++; }
  }
  return JSON.parse(out.replace(/,(\s*[}\]])/g, '$1'));
}

const cfg = parseJsonc(fs.readFileSync(src, 'utf8'));
if (!cfg.name) { console.error(`${src} has no "name"`); process.exit(1); }
if (!cfg.main) { console.error(`${src} has no "main": a Worker with only static files fits cloudflare-pages better`); process.exit(1); }
if (cfg.env) console.error(`note: ${src} has "env" sections; the pipeline deploys the top level (Worker "${cfg.name}")`);

const main = path.basename(cfg.main).replace(/\.(ts|tsx|mjs|cjs|jsx)$/, '.js').replace(/(\.js)?$/, '.js');
if (!fs.existsSync(path.join(outdir, main))) {
  console.error(`expected the bundled Worker at ${path.join(outdir, main)}; found: ${fs.readdirSync(outdir).join(', ')}`);
  process.exit(1);
}
delete cfg.build;
delete cfg.env;
cfg.main = main;
cfg.no_bundle = true;
if (cfg.assets) cfg.assets = { ...cfg.assets, directory: '../site' };
else cfg.assets = { directory: '../site' };
if (cfg.preview_urls === undefined) cfg.preview_urls = true;
fs.writeFileSync(path.join(outdir, 'wrangler.json'), JSON.stringify(cfg, null, 2) + '\n');
console.log(`Wrote ${path.join(outdir, 'wrangler.json')} for the Worker "${cfg.name}" (main ${main}).`);
