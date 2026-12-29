// Launch only our own listen-only test runner against a disposable local room.
const fs=require('node:fs'),path=require('node:path'),{spawn}=require('node:child_process');
const wait=require('node:timers/promises').setTimeout;
const {chromium}=require('playwright');
const dir=fs.mkdtempSync(path.resolve('.tools/memory-'));
const file=n=>path.join(dir,n);
const exe=process.argv[2]||'apps/client/build/windows/x64/runner/Release/voxtower.exe';
const launch=(cmd,args,opts={})=>spawn(cmd,args,{windowsHide:true, ...opts});
(async()=>{
 // Native WebRTC excludes loopback ICE candidates. The test signaling server stays loopback-only.
 const mediaIP=process.env.VOX_TEST_MEDIA_IP||Object.entries(require('node:os').networkInterfaces())
   .filter(([k])=>/^(Ethernet|Wi-Fi|以太网|WLAN)/i.test(k)).flatMap(([,v])=>v)
   .find(a=>a.family==='IPv4'&&/^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[0-1])\.)/.test(a.address))?.address;
 if(!mediaIP)throw Error('Set VOX_TEST_MEDIA_IP to a local private IPv4');
 const core=launch('dist/voxtower-core.exe',['-listen','127.0.0.1:18569','-station-dir',dir,'-media-port','18472','-media-ip',mediaIP,'-web','apps/client/build/site']);
 let browser,desktop,monitor;
 try{
  browser=await chromium.launch({channel:'chrome',headless:true,args:['--use-fake-device-for-media-stream','--use-fake-ui-for-media-stream','--mute-audio','--allow-loopback-in-peer-connection']});
  if(core.exitCode!==null)throw Error('test core failed');
  const p=await browser.newPage();
  p.setDefaultTimeout(8500);
  await p.goto('http://127.0.0.1:18569/#server');
  await p.fill('#nick','模拟用户');
  await p.fill('#password',fs.readFileSync(file('password.txt'),'utf8').trim());
  await p.check('#mic');await p.click('#join');
  await p.click('[data-kind="voice"][data-name="大厅"]');
  await p.click('#mute:enabled');
  await p.fill('#draft','双人语音测试');await p.click('#send');
  desktop=launch(path.resolve(exe),[],{env:{...process.env,VOX_MEMORY_TEST:dir},stdio:'inherit'});
  const log=[];
  monitor=launch('powershell.exe',['-NoProfile','-File','scripts/Measure-Test.ps1',String(desktop.pid),dir]);
  monitor.stdout.on('data',b=>{log.push(b);process.stdout.write(b)});
  monitor.stderr.pipe(process.stderr);
  for(let i=0;i<4*(Number(process.env.VOX_MEMORY_SECONDS||12)+95+3*Number(process.env.VOX_MEMORY_CYCLES||4))&&desktop.exitCode===null;i++)await wait(250);
  if(desktop.exitCode!==0)throw Error('fixture exit '+desktop.exitCode);
  if(process.env.VOX_TEST_CHANNELS==='1')console.log('Windows channel create/edit/cleanup:',fs.readFileSync(file('channels-ok'),'utf8'));
  await wait(1650);
  fs.writeFileSync(file('stats'),Buffer.concat(log));
  if(process.env.VOX_MEMORY_BACKGROUND==='1')console.log('Background RTP:',fs.readFileSync(file('backgroundPackets'),'utf8'));
  if(process.env.VOX_MEMORY_REJOIN==='1')console.log('Rejoined:',fs.readFileSync(file('rejoined'),'utf8'),'Native releases:',fs.readFileSync(file('released'),'utf8'));
  console.log('RTP packets:',fs.readFileSync(file('rtp'),'utf8'),path.basename(dir));
 }finally{
  if(monitor?.exitCode===null)monitor.kill();
  if(desktop?.exitCode===null)desktop.kill();
  await browser?.close();core.kill();
 }
})().catch(e=>{console.error(e.message);process.exitCode=1});
