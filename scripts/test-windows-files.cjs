// Run against the windows_files.dart fixture, then rebuild lib/main.dart.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {spawn}=require('node:child_process');
const {setTimeout:wait}=require('node:timers/promises');
const {chromium}=require('playwright');
const {choose,download}=require('./test-attachments.cjs');
async function main(){
 const dir=fs.mkdtempSync(path.resolve('.tools/files-test-'));
 const file=name=>path.join(dir,name);
 const core=spawn('dist/voxtower-core.exe',['-listen','127.0.0.1:18566','-web','apps/client/build/site'],{windowsHide:true});
 let desktop,browser;
 try{
  browser=await chromium.launch({channel:'chrome',headless:true,args:['--use-fake-device-for-media-stream','--use-fake-ui-for-media-stream','--mute-audio']});
  assert.equal(core.exitCode,null);
  desktop=spawn('apps/client/build/windows/x64/runner/Release/voxtower.exe',[],{windowsHide:true,env:{...process.env,VOX_FILE_TEST:dir}});
  const page=await browser.newPage();
  page.setDefaultTimeout(14000);
  page.on('pageerror',e=>console.error(e.message));
  for(let i=0;i<80&&!fs.existsSync(file('url'));i++)await wait(100);
  const url=fs.readFileSync(file('url'),'utf8');
  assert.equal(new URL(url).origin,'http://127.0.0.1:18566');
  await page.goto(url);
  await page.fill('#nick','Browser');
  await page.check('#mic');
  await page.click('#join');
  await page.waitForSelector('.attachment:has-text("from-windows.bin")');
  const expected=Buffer.alloc(150001);
  for(let i=0;i<expected.length;i++)expected[i]=i%256;
  await download(page,'.attachment button:has-text("接收")',expected);
  console.log('OK DPAPI / gate / native receiver volume / Windows -> browser, exact bytes');
  const bytes=require('node:crypto').randomBytes(230019);
  await choose(page,'from-web.bin',bytes);
  for(let i=0;i<100&&!fs.existsSync(file('received'));i++)await wait(100);
  assert(fs.readFileSync(file('received')).equals(bytes));
  await page.fill('#draft','done');
  await page.click('#send');
  for(let i=0;i<40&&desktop.exitCode===null;i++)await wait(100);
  assert.equal(desktop.exitCode,0);
  console.log('OK browser -> Windows, exact bytes and text');
 }finally{
  if(desktop?.exitCode!==0 && fs.existsSync(file('status')))console.log(fs.readFileSync(file('status'),'utf8'));
  if(desktop?.exitCode===null)desktop.kill();
  if(browser)await browser.close();
  core.kill();
  for(const key of ['received','url','status','stations.json'])if(fs.existsSync(file(key)))fs.unlinkSync(file(key));
  fs.rmdirSync(dir);
 }
}
main().catch(e=>{console.error(e);process.exitCode=1});
