// Disposable station test. No live credentials, audio capture or external servers.
const { chromium } = require('playwright');
const path=require('node:path'),fs=require('node:fs'),cp=require('node:child_process');
const assert=require('node:assert/strict');
const {setTimeout:delay}=require('node:timers/promises');
const base='http://127.0.0.1:19582';
const password='test profile passphrase 你好';
const core=cp.spawn(process.env.VOX_TEST_CORE||'dist/voxtower-core.exe',['-listen','127.0.0.1:19582','-web','apps/client/build/site'],{windowsHide:true,stdio:'ignore'});
const dir=fs.mkdtempSync(path.resolve('.tools','profile-test-'));
let browser;
async function run(){
 browser=await chromium.launch({channel:'chrome',headless:true,args:['--mute-audio']});
 const page=await browser.newPage({acceptDownloads:true,viewport:{width:1220,height:820}});
 page.setDefaultTimeout(15000);
 page.on('pageerror',e=>console.error(e.message.slice(0,120)));
 await page.goto(base);
 await page.waitForSelector('#join:enabled',{state:'attached'});
 await page.evaluate(async site=>{
  localStorage.setItem('voxtower.sites',JSON.stringify([site]));
  localStorage.setItem('voxtower.settings.v1',JSON.stringify({gain:155,autoConnect:false}));
  await window.voxCredential('save',site,'test-user','fixture-secret-38');
 },base);
 await page.reload();
 async function open(){
  if(await page.isVisible('#menu'))await page.click('#menu');
  await page.click('#safety-open');
  await page.waitForSelector('#safety[open]');
 }
 await open();
 await page.check('#trusted-packs');
 await page.check('#backup-login');
 await page.fill('#backup-pass',password);await page.fill('#backup-again',password);
 const download=page.waitForEvent('download');
 await page.click('#backup-export');
 const dest=path.join(dir,'web.vtbackup');
 await (await download).saveAs(dest);
 const bytes=fs.readFileSync(dest);
 assert(!bytes.includes('fixture-secret')&&!bytes.includes('test-user'));
 assert.equal(await page.inputValue('#backup-pass'),'');
 page.on('dialog',d=>d.accept());
 await page.click('#backup-erase');
 await page.locator('#backup-note').filter({hasText:'已清除'}).waitFor();
 const stored=()=>page.evaluate(()=>window.voxCredential('load',location.origin,'',''));
 assert.equal(await stored(),'');
 await page.fill('#backup-pass','wrong test password');
 await page.setInputFiles('#backup-file',dest);
 await page.locator('#backup-note').filter({hasText:'失败'}).waitFor();
 assert.equal(await stored(),'');
 await page.fill('#backup-pass',password);
 await page.check('#backup-login');
 await Promise.all([page.waitForEvent('load'),page.setInputFiles('#backup-file',process.env.VT_NATIVE_FIXTURE||dest)]);
 assert.equal(JSON.parse(await stored())[1],'fixture-secret-38');
 await page.setViewportSize({width:350,height:720});
 await open();await delay(150);
 assert(await page.isChecked('#trusted-packs'));
 assert(await page.locator('#safety').evaluate(d=>d.scrollWidth<=d.clientWidth+1));
 console.log('PASS: private export, clear, bad password, import, mobile layout, signed-only persistence');
 console.log('Fixture:',dest);
}
run().catch(e=>{console.error(e.message.slice(0,400));process.exitCode=1}).finally(async()=>{core.kill();await browser?.close();});
