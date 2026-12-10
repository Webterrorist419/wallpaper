// Development preview smoke test. Not part of the production site runtime.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
const origin=process.argv[2]||'http://127.0.0.1:4173';
for(const lang of ['en','ru','de','es','fr','pt','tr','pl','id','hi','it']){
  const r=await fetch(`${origin}/${lang}/`);assert.equal(r.status,200);const text=await r.text();assert.ok(text.includes(`<html lang="${lang}"`));assert.ok(text.includes('<h1>'));assert.ok(text.includes('wallpaper-card'));
}
console.log('PASS HTTP GET: 11 language pages contain main gallery content without script execution');
const head=await fetch(`${origin}/en/`,{method:'HEAD'});assert.equal(head.status,200);assert.equal((await head.arrayBuffer()).byteLength,0);
const manifest=await (await fetch(`${origin}/data/wallpapers.json`)).json();
const items=await (await fetch(origin+manifest.pages[0])).json();const w=items[0];
const bytes=Buffer.from(await (await fetch(origin+w.original)).arrayBuffer());assert.equal(createHash('sha256').update(bytes).digest('hex'),w.sha256);
const range=await fetch(origin+w.original,{headers:{Range:'bytes=0-31'}});assert.equal(range.status,206);assert.equal((await range.arrayBuffer()).byteLength,32);
console.log('PASS HTTP HEAD, original download SHA-256 and Range 206');
for(const resource of ['/incoming/','/scripts/process-wallpapers.sh','/backups/','/config/site.json','/state/records/','/unknown-page/'])assert.equal((await fetch(origin+resource)).status,404);
for(const method of ['POST','PUT','PATCH','DELETE'])assert.ok([403,405].includes((await fetch(origin+'/en/',{method})).status));
console.log('PASS preview HTTP: private paths inaccessible, 404, non-GET/HEAD methods denied');
