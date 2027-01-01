// Runs a disposable loopback station. Chrome only uses fake audio devices.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const {spawn}=require('node:child_process');
const {chromium}=require('playwright');
const assert=require('node:assert/strict');
const wait=require('node:timers/promises').setTimeout;
const proxy=process.env.VOX_PUBLIC_TEST==='1', folder='.tools/node-public-test/';
const dir=fs.mkdtempSync('.tools/station-test-');
const base=proxy?'https://127.0.0.1:18443':'http://127.0.0.1:18564';
let core,browser;
// Run with --legacy to verify personal preferences against the previous binary.
const legacy=process.argv.includes('--legacy');
// Chromium excludes local loopback candidates unless enabled for this fixture.
const args=['--use-fake-device-for-media-stream','--use-fake-ui-for-media-stream','--mute-audio','--allow-loopback-in-peer-connection'];
const server=['-listen',proxy?'127.0.0.1:18987':'127.0.0.1:18564','-web','apps/client/build/site','-station-dir',dir,'-media-port','18479'];
if(proxy){
 const cert=new crypto.X509Certificate(fs.readFileSync(folder+'test.crt'));
 args.push('--ignore-certificate-errors-spki-list='+crypto.createHash('sha256').update(cert.publicKey.export({format:'der',type:'spki'})).digest('base64'));
 server.push('-public',base,'-host-key-file',folder+'host.key','-stun-port','18478');
}
async function run(){
 core=spawn(path.resolve(legacy?'dist/VoxTower-V20/client/voxtower-core.exe':(process.env.VOX_TEST_CORE||'dist/voxtower-core.exe')),server,{windowsHide:true});
 core.stderr.pipe(process.stderr);
 await wait(600);
 assert.equal(core.exitCode,null);
}
const secret=file=>fs.readFileSync(path.join(dir,file),'utf8').trim();
const select=async(p,kind,name)=>{
 if(await p.isVisible('#channel-menu'))await p.click('#channel-menu');
 await p.click('[data-kind="'+kind+'"][data-name="'+name+'"]');
};
// Avoid the in-page eval used by waitForFunction under the production CSP.
async function until(page,predicate,arg,{timeout=13500}={}){
 const end=Date.now()+timeout;
 do{
   if(await page.evaluate(predicate,arg))return;
   await wait(80);
 }while(Date.now()<end);
 throw Error("Timed out waiting for "+predicate.toString()+" "+JSON.stringify(arg));
}
const has=(p,sel,txt)=>until(p,([s,t])=>document.querySelector(s)?.textContent.includes(t),[sel,txt]);
async function manage(page,mode){
 const section=['security','maintenance','rotateAdmin','signOut'].includes(mode)?'安全与维护':['nodeTraffic','hostSecret','community','communityLimits'].includes(mode)?'临时协调服务':
   ['bandwidth','traffic'].includes(mode)?'流量监控与带宽保护':
   ['access','group','assign','dropGroup','previewRole','archive','restore','ban','unban'].includes(mode)?'频道与权限':'常驻服务器设置';
 await page.locator('#management-sections').getByRole('button',{name:section,exact:true}).click();
 await page.selectOption('#access-action',mode);
}
async function login(name,admin,width=1140,mode='guest',personal='test-role-account',takeover=false){
 const p=await browser.newPage({viewport:{width,height:800}});
 p.setDefaultTimeout(13500);
 p.on('pageerror',e=>console.error('page error',e.message.slice(0,140)));
 await p.addInitScript(()=>{
  window.links=[];
  window.RTCPeerConnection=new Proxy(window.RTCPeerConnection,{construct(ctor,args){
   const pc=new ctor(...args);window.links.push(pc);return pc;
  }});
 });
 await p.goto(base+'/#server');
 await p.waitForSelector('#server:visible');
 await p.fill('#nick',name);
 await p.fill('#password',secret('password.txt'));
 if(mode!=='guest'){
   await p.selectOption('#account-mode',mode);
   await p.fill('#account-secret',personal);
   if(takeover)await p.check('#takeover');
   await p.check('#remember');
 }
 if(admin){
   await p.fill('#admin-key',secret('admin.key'));
   await p.check('#remember');
 }
 await p.click('#join');await p.waitForSelector('#room:visible');
 await p.waitForSelector('#draft:enabled');
 assert.equal(await p.inputValue('#password'),'');
 assert(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
 return p;
}
async function audioStats(p){
 return p.evaluate(async()=>{
  const out=[];
  for(const pc of window.links.filter(c=>c.connectionState!=='closed')){
   const reports=await pc.getStats();
   const s={state:pc.connectionState,tx:0,rx:0,energy:0};
   for(const r of reports.values()){
    if(r.type==='outbound-rtp')s.tx+=r.packetsSent;
    if(r.type==='inbound-rtp'){s.rx+=r.packetsReceived;s.energy+=r.totalAudioEnergy||0}
   }
   out.push(s);
  }
  return out;
 });
}
async function transferTest(){
 const a=await login('站长',true,1140,'register'),b=await login('手机',false,375);
 const panel=async mode=>{await a.click('#open-access');await manage(a,mode)};
 await panel('overview');await has(a,'#access-fields','语音端口');
 await manage(a,'traffic');
 await has(a,'#access-fields','UTC');
 await manage(a,'previewRole');
 await has(a,'#access-fields','文字频道');
 await a.selectOption('#access-target','member');await has(a,'#access-fields','综合');
 assert(!await a.isVisible('#access-save'));
 await manage(a,'content');
 await a.selectOption('#access-fileMiB','5');
 await a.check('#access-membersUpload');await a.check('#access-confirm');await a.click('#access-save');
 await a.waitForSelector('#account-result');await a.click('#access-close');
 await b.waitForSelector('#attach:disabled',{state:'attached'});
 const files=require('./test-attachments.cjs');
 const payload=crypto.randomBytes(2*1024*1024+557);
 await files.choose(a,'cancel.bin',payload);
 await a.click('#transfer-stop');await a.waitForSelector('#transfer-bar',{state:'hidden'});
 const interrupt=async(p,kind)=>p.evaluate(kind=>{
  const old=WebSocket.prototype.send;
  window.checkpoints=[];
  WebSocket.prototype.send=function(data){
   const f=typeof data==='string'?JSON.parse(data):{};
   if(f.type===kind&&f.mode==='part'){
    window.checkpoints.push(f.offset);
    if(window.checkpoints.length===8){this.close();return;}
   }
   return old.call(this,data);
  };
 },kind);
 await interrupt(a,'upload');
 await files.choose(a,'test.bin',payload);
 await a.click('#transfer-pause');await has(a,'#transfer-label','暂停');await wait(300);
 await a.click('#transfer-pause');
 await has(b,'#messages','test.bin');
 assert(!(await b.innerText('#messages')).includes('cancel.bin'));
 await b.click('#messages .attachment button');
 await b.click('#transfer-stop');
 await b.waitForSelector('#transfer-bar',{state:'hidden'});
 await interrupt(b,'download');
 await files.download(b,'#messages .attachment button',payload);
 for(const page of [a,b]){
  const marks=await page.evaluate(()=>window.checkpoints);
  assert(marks.length>10&&marks[7]>0&&marks[8]===marks[7],JSON.stringify(marks));
 }
 console.log('OK: disconnected upload and download resumed at acknowledged byte offsets');
 assert(await b.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
 console.log('OK: health, role preview, registered-only upload, cancel, retry and 2+ MiB mobile byte comparison');
}
async function networkTest(){
 const p=await login('弱网测试',false);
 await select(p,'voice','大厅');
 await until(p,()=>window.links.some(pc=>pc.connectionState==='connected'));
 await p.evaluate(()=>{
    const pc=window.links.find(c=>c.connectionState==='connected');
    window.testSender=pc.getSenders()[0];
    window.netLoss=.17;
    const stats=pc.getStats.bind(pc);
    pc.getStats=async(...args)=>{
      const reports=await stats(...args);
      const copy=new Map(reports);
      copy.set('feedback',{id:'feedback',type:'remote-inbound-rtp',timestamp:performance.now(),fractionLost:window.netLoss,roundTripTime:.05,jitter:.01});
      return copy;
    }
 });
 const cap=async n=>until(p,v=>window.testSender.getParameters().encodings[0].maxBitrate===v,n,{timeout:23000});
 await has(p,'#summary','弱网');
 assert.equal(await p.evaluate(()=>window.testSender.getParameters().encodings[0].maxBitrate),undefined);
 const adaptive=async on=>{
  await p.click('#mixer');
  await p.setChecked('#adaptive',on);
  await p.click('#close-settings');
  assert.equal(await p.evaluate(()=>JSON.parse(localStorage.getItem('voxtower.settings.v1')).adaptive),on);
 };
 await adaptive(true);
 await cap(16000);
 await adaptive(false);
 await cap(64000);
 await adaptive(true);
 try{await cap(16000)}catch(err){console.error(await p.evaluate(()=>[window.testSender.getParameters().encodings,document.querySelector('#summary').textContent]));throw err}
 await has(p,'#summary','弱网');
 await p.evaluate(()=>{window.netLoss=0});
 await cap(24000);await cap(64000);
 assert.equal(await p.evaluate(()=>window.links.length),1);
 console.log('OK: simulated congestion and recovery on one live sender, 16 then 24 then 64 kbps');
}
async function repairTest(){
 const p=await login('掉线测试',false);
 await select(p,'voice','大厅');
 await until(p,()=>window.links.some(pc=>pc.connectionState==='connected'));
 await p.click('#mute');
 await until(p,()=>window.links.some(pc=>pc.getSenders().some(x=>x.track?.enabled)));
 await p.evaluate(()=>{
    const pc=window.links.find(c=>c.connectionState==='connected');
    Object.defineProperty(pc,'connectionState',{configurable:true,get:()=>'disconnected'});
    pc.dispatchEvent(new Event('connectionstatechange'));
 });
 await until(p,()=>window.links.length>=2&&window.links.at(-1).connectionState==='connected');
 assert(await p.evaluate(()=>window.links.at(-1).getSenders().every(s=>!s.track?.enabled)));
 await has(p,'#summary','大厅');
 await p.evaluate(()=>window.dispatchEvent(new Event('online')));
 await wait(500);
 assert.equal(await p.evaluate(()=>window.links.length),2);
 console.log('OK: simulated WebRTC outage, one seat recovery, muted microphone, healthy link unchanged on network event');
}
async function inboxSyncTest(){
 const writer=await login('发信人',false);
 const desktop=await login('收信人',false,1140,'register');
 const inbox=async p=>{
   await p.click('#chat-tools');
   await p.locator('#actions').getByText('未读与提醒',{exact:true}).click();
   await p.waitForSelector('#inbox-panel:visible');
 };
 const row=(p,key)=>p.locator('.alert-pref').filter({hasText:key});
 const send=async text=>{
    await writer.fill('#draft',text);await writer.click('#send');await has(writer,'#messages',text);
 };
 await send('在线已读');
 await has(desktop,'#messages','在线已读');
 await desktop.click('#leave');
 await has(writer,'#count','1 / 20');
 await send('离线第一条');
 await select(writer,'text','组队');await has(writer,'#chat-title','组队');
 await send('次频道的普通消息');await send('@收信人 次频道的提及');
 const mobile=await login('收信人',false,375,'login');
 await has(mobile,'#jump-chat','1 条未读');
 await inbox(mobile);
 await has(mobile,'#inbox-note','账号同步');
 await row(mobile,'组队').getByText('2 条未读',{exact:false}).click();
 await has(mobile,'#chat-title','组队');
 await has(mobile,'.located','次频道的普通消息');
 await select(mobile,'voice','大厅');
 await has(mobile,'#summary','大厅');
 const next=await login('收信人',false,1140,'login','test-role-account',true);
 await has(mobile,'#error','接替登录');
 await has(next,'#summary','未加入语音');
 await has(next,'#jump-chat','1 条未读');
 await inbox(next);
 assert.equal(await row(next,'组队').getByText('条未读',{exact:false}).count(),0);
 await next.click('#inbox-read');
 await next.click('#inbox-close');
 await next.click('#leave');await has(writer,'#count','1 / 20');
 const fresh=await login('收信人',false,375,'login');
 await inbox(fresh);
 assert(await fresh.isDisabled('#inbox-read'));
 await fresh.click('#inbox-close');
 await fresh.evaluate(()=>window.dispatchEvent(new Event('online')));
 await has(fresh,'#count','2 / 20');
 console.log('OK: active read, offline selected and secondary channel catch-up, mobile jump, explicit handoff, no voice takeover, mark all and fresh login');
}
async function managementTest(){
 const guest=await login('朋友',false);
 const a=await login('站长',true,1140,'register');
 await has(a,'#channels','已绑定管理员');
 await a.click('#leave');
 await has(guest,'#count','1 / 20');
 const owner=await login('站长',false,1140,'login');
 await has(owner,'#channels','已绑定管理员');
 await owner.waitForSelector('#open-access');
 const panel=async (mode,target)=>{
  await owner.click('#open-access');await manage(owner,mode);
  if(target)await owner.selectOption('#access-target',target);
 };
 const save=async()=>{
   await owner.check('#access-confirm');await owner.click('#access-save');
   await owner.waitForSelector('#account-result');await owner.click('#access-close');
 };
 await panel('nodeTraffic');await has(owner,'#access-fields','STUN');await owner.click('#access-close');
 await panel('serverPassword');
 const changed='session-test-password-30';
 await owner.fill('#access-adminKey',secret('admin.key'));await owner.fill('#access-secret',changed);await owner.fill('#access-repeat',changed);await save();
 assert.equal(secret('password.txt'),changed);
 await panel('overview');await has(owner,'#access-fields','站长');
 await owner.click('#access-close');
 await select(guest,'text','组队');await has(guest,'#chat-title','组队');
 await guest.fill('#draft','archive-text');await guest.click('#send');
 await has(guest,'#messages','archive-text');
 await panel('archive','text:组队');await save();
 await has(guest,'#chat-title','综合');
 assert.equal(await guest.locator('[data-name="组队"]').count(),0);
 await select(owner,'text','组队');
 await has(owner,'#messages','archive-text');
 assert(await owner.isDisabled('#draft'));
 await panel('restore','text:组队');await save();
 await select(guest,'text','组队');await has(guest,'#messages','archive-text');
 await panel('content');
 await owner.selectOption('#access-lines','50');await owner.selectOption('#access-minutes','360');
 await owner.check('#access-uploadsOff');await save();
 await guest.waitForSelector('#attach:disabled',{state:'attached'});
 await panel('audit');
 const file=owner.waitForEvent('download');
 await owner.click('#export-audit');
 const filePath=await (await file).path();
 const json=fs.readFileSync(filePath,'utf8');
 assert(!json.includes(secret('admin.key'))&&!json.includes('archive-text'));
 for(const action of ['bind','archive','restore','content'])assert(JSON.parse(json).some(row=>row.event===action));
 await owner.click('#access-close');
 const admin=await login('临时管理',true);
 await admin.click('#open-access');await manage(admin,'unbind');
 await admin.selectOption('#access-target','站长');
 await admin.fill('#access-adminKey',secret('admin.key'));await admin.check('#access-confirm');
 await admin.click('#access-save');
 await has(owner,'#error','绑定已解除');
 const member=await login('站长',false,375,'login');
 assert.equal(await member.locator('#open-access').count(),0);
 console.log('OK: persistent administrator, cross-browser login without key, overview, archive fallback/restore, read-only, retention, log export, revoke and mobile login');
}
async function accountTest(){
 const a=await login('管理',true),u=await login('朋友甲',false),g=await login('访客',false);
 await has(a,'#count','3 / 20');
 const admin=async(mode,target)=>{
  await a.click('#open-access');await manage(a,mode);
  if(target)await a.selectOption('#access-target',target);
 };
 const save=async p=>{
   await p.click('#access-save');
   await p.waitForSelector('#account-result');
   const text=await p.textContent('#account-result');
   await p.click('#access-close');
   return text;
 };
 const getCode=message=>message.split('\n\n')[1];
 await admin('policy');
 await a.selectOption('#access-guests','listen');await a.check('#access-confirm');
 await save(a);
 await g.waitForSelector('#draft:disabled');
 await u.click('#open-account');
 await u.fill('#access-secret','password-one');
 await u.fill('#access-repeat','password-one');await save(u);
 await u.waitForSelector('#draft:enabled');
 await admin('access','text:组队');
 await a.check('#access-private');await a.check('#access-members');await a.check('#access-confirm');
 await a.click('#access-save');
 await g.waitForSelector('[data-name="组队"]',{state:'detached'});
 await select(u,'text','组队');await has(u,'#chat-title','组队');
 await u.click('#open-account');
 await u.fill('#access-current','password-one');await u.fill('#access-secret','password-two');await u.fill('#access-repeat','password-two');
 await save(u);
 await u.click('#open-account');await u.selectOption('#access-action','backup');
 await u.fill('#access-current','password-two');
 const code=getCode(await save(u));
 assert.equal(code.length,32);
 async function recover(code,pass){
   const page=await browser.newPage({viewport:{width:375,height:750}});
   page.setDefaultTimeout(9500);
   await page.goto(base+'/#server');await page.fill('#nick','朋友甲');
   await page.selectOption('#account-mode','recover');
   await page.fill('#password',secret('password.txt'));
   await page.fill('#recovery-code',code);
   await page.fill('#account-secret',pass);await page.fill('#account-repeat',pass);
   await page.click('#join');await has(page,'#error','密码已重置');
   assert.equal(await page.inputValue('#recovery-code'),'');
   await page.close();
 }
 await recover(code,'password-three');
 await has(u,'#error','密码已重置');
 await admin('issue','朋友甲');await a.check('#access-confirm');
 const temp=getCode(await save(a));
 assert.equal(temp.length,32);
 await recover(temp,'password-four');
 const v=await login('朋友甲',false,375,'login','password-four');
 await v.waitForSelector('#draft:enabled');
 await admin('audit');
 const log=await a.textContent('#access-fields');
 assert(log.includes('重置密码')&&!log.includes(temp)&&!log.includes(code));
 console.log('OK: guest limits, in-place upgrade, members-only channels, change, self recovery, session revocation, admin recovery and new login');
}
async function accessTest(){
 const a=await login('管理员甲',true),g=await login('游客乙',false);
 let u=await login('正式账号',false,375,'register');
 await has(a,'#count','3 / 20');
 assert.equal(await u.locator('#open-access').count(),0);
 assert.equal(await u.inputValue('#account-secret'),'');
 async function panel(action,target){
  await a.click('#open-access');
  await manage(a,action);
  if(target)await a.selectOption('#access-target',target);
 }
 async function save(){
  if(await a.isVisible('#access-confirm'))await a.check('#access-confirm');
  await a.click('#access-save');
  await a.waitForSelector('#access-panel',{state:'hidden'});
 }
 await panel('group');await a.fill('#access-name','战队');
 await a.check('#access-noFiles');await save();
 await panel('assign','正式账号');await a.selectOption('#access-group','战队');await save();
 await u.waitForSelector('#attach:disabled',{state:'attached'});
 await panel('access','text:组队');
 await a.fill('#access-category','内部');await a.check('#access-private');
 await a.check('#access-allow-战队');await a.fill('#access-secret','test-channel');await save();
 await g.waitForSelector('[data-name="组队"]',{state:'detached'});
 await has(u,'#channels','内部');
 await select(u,'text','组队');
 await u.fill('#unlock-secret','test-channel');await u.click('#unlock-submit');
 await has(u,'#chat-title','组队');
 await u.fill('#draft','组内测试');await u.click('#send');
 await select(a,'text','组队');await has(a,'#room','组内测试');
 await panel('assign','正式账号');await a.selectOption('#access-group','');await save();
 await has(u,'#chat-title','综合');
 assert.equal(await u.locator('[data-name="组队"]').count(),0);
 await u.click('#leave');
 await has(a,'#count','2 / 20');
 await u.goto(base+'/');
 await u.click('#open-favorites');
 await u.click('.bookmark button:first-child');
 await u.waitForSelector('#draft:enabled');
 await has(a,'#count','3 / 20');
 await panel('ban','正式账号');
 assert(!await a.isChecked('#access-blockIP'));await a.check('#access-confirm');await save();
 await has(a,'#count','2 / 20');await has(u,'#error','封禁');
 await panel('unban');await a.check('#access-confirm');await save();
 await panel('audit');await has(a,'#access-fields','正式账号');
 assert(!(await a.textContent('#access-fields')).includes('test-channel'));
 await a.click('#access-close');
 u=await login('正式账号',false,375,'login');
 await has(a,'#count','3 / 20');
 console.log('OK: registration, roles, mobile private channel unlock, live revocation, saved login, ban, unban, audit and login');
}
async function main(){
 await run();
 browser=await chromium.launch({channel:'chrome',headless:true,args});
 if(process.argv.includes('--security')){
  const a=await login('测试管理员',true);
  const g=await login('测试来宾',false,360);
  await has(a,'#count','2 / 20');
  await a.click('#open-access');
  await manage(a,'security');
  await has(a,'#access-fields','核心 V'+(process.env.VOX_EXPECT_CORE || '39'));
  const header=await a.request.get(base);
  assert(header.headers()['content-security-policy'].includes("'sha256-"));
  assert(!(await a.textContent('#access-fields')).includes(secret('admin.key')));
  for(const width of [360,1140]){
   await a.setViewportSize({width,height:780});
   for(const action of ['security','maintenance','rotateAdmin','signOut']){
    await manage(a,action);
    assert(await a.locator('#access-panel').evaluate(p=>p.scrollWidth<=p.clientWidth+1));
   }
  }
  await a.check('#access-confirm');await a.click('#access-save');
  await has(a,'#account-result','已断开');
  await has(a,'#count','1 / 20');await a.click('#access-close');
  await a.click('#open-access');await manage(a,'maintenance');
  await a.check('#access-closed');await a.fill('#access-message','测试维护');
  await a.check('#access-confirm');await a.click('#access-save');await has(a,'#account-result','已开启');
  await g.goto(base+'/#server');await g.fill('#nick','guest');await g.fill('#password',secret('password.txt'));await g.click('#join');await has(g,'#error','测试维护');
  console.log('OK: CSP, mobile/desktop security forms, remote logout and maintenance');
  return;
 }
 if(process.argv.includes('--sections')){
   const admin=await login('管理测试',true);
   await admin.click('#open-access');
   assert.equal(await admin.textContent('#access-title'),'服务器管理');
   for(const width of [1140,340]){
     await admin.setViewportSize({width,height:690});
     for(const mode of ['serverPassword','nodeTraffic','access','bandwidth']){
       await manage(admin,mode);
       assert(await admin.locator('#access-panel').evaluate(p=>p.scrollWidth<=p.clientWidth+1));
       if(mode==='serverPassword')await admin.fill('#access-adminKey','test-only');
       if(mode==='nodeTraffic'){
         assert.equal(await admin.locator('#access-adminKey').count(),0);
         assert.equal(await admin.locator('#access-action option[value=community]').count(),0);
         assert(!await admin.isVisible('#access-save'));
       }
     }
   }
   console.log('OK: admin sections, secret clearing, private server visibility and mobile layout');
   return;
 }
 if(process.argv.includes('--handoff')){
   const a=await login('管理',true,1140,'register');
   const b=await login('手机',false,375);
   await has(a,'#count','2 / 20');
   for(const [preset,mbps] of [['three',3],['custom',4.5]]) {
     await a.click('#open-access');await manage(a,'bandwidth');
     await a.selectOption('#access-preset',preset);
     if(preset==='custom')await a.fill('#access-mbps',String(mbps));
     await a.click('#access-save');await has(a,'#account-result','已生效');await a.click('#access-close');
     await a.click('#open-access');await manage(a,'overview');
     await has(a,'#access-fields','出口 '+mbps+' Mbps');await a.click('#access-close');
   }
   for(const p of [a,b])await select(p,'voice','大厅');
   for(const p of [b,a]){
     await until(p,()=>window.links.filter(c=>c.connectionState==='connected').length===2);
     await p.click('#mute');
     await until(p,()=>window.links.some(c=>c.connectionState==='connected'&&c.getSenders().some(x=>x.track?.enabled)));
     // Keep the old signalling socket alive while changing network.
     await p.evaluate(()=>{
       window.prior=window.links.length;
       window.dispatchEvent(new Event('offline'));window.dispatchEvent(new Event('online'));
     });
     await until(p,()=>window.links.slice(window.prior).filter(c=>c.connectionState==='connected').length===2);
     assert(await p.evaluate(()=>window.links.slice(window.prior).every(c=>c.getSenders().every(x=>!x.track?.enabled))));
     await has(p,'#summary','大厅');
     await has(p,'#count','2 / 20');
     await p.click('#mute');
     await until(p,()=>window.links.slice(window.prior).some(c=>c.getSenders().some(x=>x.track?.enabled)));
     await p.click('#mute');
   }
   await a.click('#leave');await has(b,'#count','1 / 20');
   await a.goto(base+'/');await a.reload();await a.click('#open-server');
   await until(a,()=>document.querySelector('#password').value.length>0);
   await a.check('#auto-connect');await a.click('#join');await a.waitForSelector('#room:visible');
   await a.click('#leave');await has(b,'#count','1 / 20');
   await a.reload();await a.waitForSelector('#room:visible');await has(a,'#count','2 / 20');
   await a.click('#leave');await a.goto(base+'/#server');await a.reload();await a.waitForSelector('#server:visible');
   assert(!await a.isVisible('#room'));
   console.log('OK: live socket replaced on network change, guest and account reconnect muted, mic re-enabled, bandwidth controls, saved automatic login and explicit route');
   return;
 }
 if(process.argv.includes('--presence')){
   const a=await login('电脑',true),b=await login('手机',false,375);
   await has(a,'#presence-summary','手机 加入了服务器');
   assert.equal(await b.isVisible('#presence'),false);
   await select(b,'voice','游戏');
   await has(a,'#presence-summary','游戏');
   await select(b,'voice','大厅');
   await has(a,'#presence-summary','从「游戏」切换到「大厅」');
   await b.click('#leave');
   await has(a,'#presence-summary','手机 离开了服务器');
   await a.click('#presence');
   const entries=(await a.innerText('#presence-items')).split('\n');
   assert.equal(entries.length,4);
   assert.equal(await a.innerText('#messages'),'');
   console.log('OK: station join, voice channel switch, leave and separate history');
   return;
 }
 if(process.argv.includes('--transfer'))return transferTest();
 if(process.argv.includes('--network'))return networkTest();
 if(process.argv.includes('--repair'))return repairTest();
 if(process.argv.includes('--sync'))return inboxSyncTest();
 if(process.argv.includes('--management'))return managementTest();
 if(process.argv.includes('--accounts'))return accountTest();
 if(process.argv.includes('--access'))return accessTest();
 const a=await login('房管',true),b=await login('成员甲',false,375),c=await login('成员乙',false);
 await has(a,'#count','3 / 20');
 assert.equal(await b.locator('[data-add]').count(),0);
 assert.equal(await b.locator('[data-edit]').count(),0);
 assert.equal(await b.locator('#open-layout').count(),0);
 if(legacy){
   assert.equal(await a.locator('#open-layout').count(),0);
   console.log('OK: old server hides layout controls');
 } else {
 await a.click('#open-layout');
 assert(await a.isDisabled('#layout-position'));
 await a.fill('#layout-topic','组队说明 <b>仅文本</b>');
 await a.click('#layout-save');
 await has(b,'[data-name="综合"] .topic','组队说明 <b>仅文本</b>');
 assert.equal(await b.locator('.topic b').count(),0);
 await a.click('#open-layout');
 await a.selectOption('#layout-channel',{label:'语音 · 闲聊'});
 await a.selectOption('#layout-position','1');
 await a.selectOption('#layout-link','组队');
 await a.click('#layout-save');
 await a.waitForSelector('[data-linked="闲聊"]');
 await a.click('[data-linked="闲聊"]');
 await has(a,'#chat-title','组队');
 await select(a,'text','综合');
 assert.deepEqual(await a.locator('[data-kind="voice"]').evaluateAll(rows=>rows.map(r=>r.dataset.name)),['大厅','闲聊','游戏']);
 console.log('OK: admin layout, descriptions, order and linked text navigation');
 }
 await a.click('[data-add="voice"]');
 await a.fill('#voice-name','开黑');
 await a.selectOption('#voice-capacity','2');
 await a.check('#voice-temporary');
 if(process.env.VOX_SCREENSHOTS)await a.screenshot({path:'.tools/editor15.png'});
 await a.click('#voice-save');
 await has(a,'#summary','开黑');
 await select(b,'voice','开黑');
 await has(a,'[data-kind="voice"][data-name="开黑"]','已满');
 await select(c,'voice','开黑');
 await has(c,'#notice','已满');
 await a.click('[data-edit="开黑"]');
 await a.selectOption('#voice-capacity','1');
 await a.click('#voice-save');
 await has(a,'#voice-error','当前人数');
 await a.selectOption('#voice-capacity','2');
 await a.check('#voice-broadcast');
 await a.click('#voice-save');
 await has(b,'#summary','仅授权成员发言');
 assert(await b.isDisabled('#mute'));
 await a.click('#mute');
 for(let i=0;i<35;i++){
   const stats=await audioStats(b);
   if(stats.some(x=>x.rx>0&&x.energy>0)&&stats.every(x=>x.tx===0))break;
   if(i===34)throw Error('broadcast audio path failed');
   await wait(250);
 }
 await select(a,'voice','游戏');
 await has(a,'[data-kind="voice"][data-name="开黑"]','1/2');
 await select(b,'voice','游戏');
 await a.waitForSelector('[data-name="开黑"]',{state:'detached'});
 await a.click('[data-edit="闲聊"]');
 await a.selectOption('#voice-capacity','5');
 await a.check('#voice-broadcast');
 await a.click('#voice-save');
 await has(c,'[data-kind="voice"][data-name="闲聊"]','0/5');
 console.log('OK: channel cap, broadcast audio without guest uplink, temporary cleanup');
 a.once('dialog',d=>d.accept('频道测试'));
 await a.click('[data-add="text"]');
 for(const p of [a,b])await select(p,'text','频道测试');
 await has(a,'#chat-title','频道测试');
 await a.fill('#draft','服务重启仍保留 <b>文字</b>');await a.click('#send');
 await has(b,'#messages','仍保留');
 assert(!(await c.innerText('#messages')).includes('仍保留'));
 await require('./test-chat.cjs')(a,b,c,select);
 const attachments=require('./test-attachments.cjs');
 await attachments.choose(a,'hello.txt',Buffer.from('hello'));
 await has(b,'#messages','hello.txt');
 const download=b.waitForEvent('download');
 await b.click('#messages .attachment button');
 const f=await download;
 assert.equal(fs.readFileSync(await f.path(),'utf8'),'hello');
 await attachments.picture(b,a);
 console.log('OK: login, authorization, channel isolation and attachments');
 for(const p of [a,b,c])await select(p,'voice','大厅');
 try{
  for(const p of [a,b,c]){
   await until(p,()=>window.links.filter(pc=>pc.connectionState==='connected').length===3);
   await p.click('#mute');
   await p.waitForSelector('#members .self-voice.talking',{state:'attached'});
   await p.waitForSelector('#channels .occupant.self-voice.talking',{state:'attached'});
  }
  console.log('OK: local activity in the station channel and member list');
  for(let i=0;i<35;i++){
   const stats=await Promise.all([a,b,c].map(audioStats));
   if(stats.every(s=>s.filter(x=>x.tx>0).length===1&&s.filter(x=>x.rx>0&&x.energy>0).length===2))break;
   if(i===34)throw Error('no audio');
   await wait(300);
  }
 }catch(e){
  for(const p of [a,b,c])console.log(await audioStats(p),await p.innerText('#notice'),await p.innerText('#summary'));
  throw e;
 }
 console.log('OK: each of 3 participants has 1 uplink and 2 non-silent incoming streams');
 await a.waitForSelector('#members li.talking');
 if(process.env.VOX_SCREENSHOTS){
   await a.screenshot({path:'.tools/station15.png'});
   await b.screenshot({path:'.tools/mobile15.png'});
 }
 const target=name=>a.locator('#members li').filter({hasText:name});
 const action=label=>a.locator('#actions').getByText(label,{exact:true}).click();
 const localMix=target('成员甲').locator('.user-volume');
 await localMix.click();
 await a.locator('#personal').fill('35');
 await a.click('#volume-save');
 await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.srcObject&&e.volume===.35));
 await localMix.click();
 await a.click('#personal-mute');
 await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.srcObject&&e.volume===0));
 assert.equal(await localMix.innerText(),'本机静音');
 await target('成员甲').click({button:'right'});
 await action('连接信息');
 await has(a,'#details',proxy?'登录 IP  127.0.0.1':'登录 IP  代理未提供');
 await a.click('#member-close');
 await c.locator('.occupant').filter({hasText:'成员甲'}).click({button:'right'});
 assert(!(await c.innerText('#actions')).includes('踢出'));
 await c.locator('#actions').getByText('连接信息').click();
 await has(c,'#details','仅本人或管理员可见');
 await c.click('#member-close');
 await target('成员甲').click({button:'right'});
 a.once('dialog',d=>d.accept('收到请回复'));
 await action('戳一戳');
 await has(b,'#poke-body','收到请回复');
 assert(!(await a.innerText('#messages')).includes('收到请回复'));
 assert(!(await c.innerText('#poke-body')).includes('收到请回复'));
 await b.click('#poke-dismiss');
 await target('成员乙').click({button:'right'});
 a.once('dialog',d=>d.accept());
 await action('踢出语音频道');
 await until(c,()=>window.links.every(pc=>pc.connectionState!=='connected'));
 await c.fill('#draft','仍能聊天');
 await c.click('#send');
 await has(c,'#messages','仍能聊天');
 console.log('OK: targeted info, private poke, voice ejection preserves text');
 await select(c,'voice','游戏');
 await until(a,()=>window.links.filter(pc=>pc.connectionState==='connected').length===2);
 await until(c,()=>window.links.filter(pc=>pc.connectionState==='connected').length===1);
 assert.equal(await c.innerText('#mute'),'开麦');
 await a.locator('#members li').filter({hasText:'成员甲'}).locator('.moderate').click();
 await action('禁言');
 await has(b,'#summary','已禁言');assert(await b.isDisabled('#mute'));
 console.log('OK: voice isolation, safe channel switch, server mute');
 core.kill();await wait(500);await run();
 await has(a,'#count','3 / 20');await has(a,'#summary','大厅');
 await has(a,'[data-kind="voice"][data-name="闲聊"]','0/5');
 await has(a,'[data-kind="voice"][data-name="闲聊"]','广播');
 await has(b,'#messages','仍保留');
 assert.equal(await a.innerText('#mute'),'开麦');
 await has(c,'#summary','游戏');
 await a.locator('#members li').filter({hasText:'成员乙'}).locator('.moderate').click();
 a.once('dialog',d=>d.accept());
 await action('踢出服务器');
 await has(c,'#error','移出');
 if(!legacy){
   await has(a,'[data-name="综合"] .topic','组队说明');
   await a.waitForSelector('[data-linked="闲聊"]');
 }
 // This peer had been server-muted before restart. It reconnects in
 // listen-only mode and explicitly rejoins to publish a new audio track.
 await select(b,'voice','大厅');
 await b.waitForSelector('#mute:enabled');
 assert.equal(await b.innerText('#mute'),'开麦');
 await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.srcObject&&e.volume===0));
 console.log('OK: restart, personal mute restored, history, muted reconnect, kick');
 const inbox=async p=>{
   await p.click('#chat-tools');
   await p.locator('#actions').getByText('未读与提醒',{exact:true}).click();
   await p.waitForSelector('#inbox-panel:visible');
 };
 const prefs=(p,key)=>p.locator('.alert-pref').filter({hasText:key});
 await select(a,'text','综合');
 await has(a,'#chat-title','综合');
 await a.fill('#draft','离线前阅读位置');await a.click('#send');
 await has(a,'#messages','离线前阅读位置');
 await inbox(a);
 if(await a.isEnabled('#inbox-read'))await a.click('#inbox-read');
 await prefs(a,'综合').getByText('仅提及和回复',{exact:true}).click();
 await prefs(a,'组队').getByText('静音',{exact:true}).click();
 await a.screenshot({path:'.tools/inbox18.png'});
 await a.click('#inbox-close');
 await a.click('#mixer');
 await a.locator('#mic-gain').fill('225');
 await until(a,()=>!document.querySelector('#mic-gain').disabled && document.querySelector('#gain-label').textContent==='225%');
 // Force a real manual opt-in before the following switch to push-to-talk.
 await a.uncheck('#gate');
 await a.waitForSelector('#gate:enabled');
 await a.check('#gate');
 await a.waitForSelector('#gate:enabled');
 await a.click('[data-tab="1"]');
 await a.locator('#volume').fill('70');
 await a.click('#close-settings');
 await a.click('#ptt');
 await a.click('#leave');
 await a.waitForSelector('#home:visible');
 await select(b,'text','综合');
 await has(b,'#messages','离线前阅读位置');
 for(const text of ['离线普通消息','@房管 离线点名']){
    await b.fill('#draft',text);await b.click('#send');await has(b,'#messages',text);
 }
 await inbox(b);
 await b.screenshot({path:'.tools/inbox18-small.png'});
 assert(await b.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
 await b.click('#inbox-close');
 await a.goto(base+'/');
 await a.waitForSelector('.bookmark');
 const stored=await a.evaluate(()=>JSON.stringify(localStorage));
 assert(!stored.includes(secret('password.txt'))&&!stored.includes(secret('admin.key')));
 await a.click('.bookmark button:first-child');
 await a.waitForSelector('#room:visible');
 await a.waitForSelector('#draft:enabled');
 await until(a,()=>document.querySelector('#gain-label').textContent==='225%' && document.querySelector('#gate').checked);
 assert.equal(await a.inputValue('#volume'),'70');
 assert.equal(await a.getAttribute('#ptt','aria-pressed'),'true');
 await select(a,'voice','大厅');
 await has(a,'#mute','按住说话');
 assert.equal(await a.innerText('#mute'),'按住说话');
 assert(await a.evaluate(()=>window.links.every(pc=>pc.getSenders().every(s=>!s.track?.enabled))));
 await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.srcObject&&e.volume===0));
 await localMix.click();
 assert((await a.innerText('#personal-scope')).includes('35%'));
 await a.click('#personal-mute');
 await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.srcObject&&Math.abs(e.volume-.245)<.0001));
 await select(a,'voice','游戏');
 await has(a,'#summary','游戏');
 await select(a,'voice','大厅');
 await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.srcObject&&Math.abs(e.volume-.245)<.0001));
 await localMix.click();
 await a.click('#personal-reset');
 await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.srcObject&&e.volume===.7));
 console.log('OK: saved mic gain, gate, output volume, PTT and muted member at login, unmute, move, reset');
 assert.equal(await a.locator('[data-add]').count(),0);
 await has(a,'#jump-chat','@ 1 条未读');
 await has(a,'#messages','离线普通消息');
 await inbox(a);
 assert.equal(await prefs(a,'组队').locator('[aria-pressed="true"]').innerText(),'静音');
 assert.equal(await prefs(a,'综合').locator('[aria-pressed="true"]').innerText(),'仅提及和回复');
 await prefs(a,'综合').getByText('1 条未读',{exact:false}).click();
 await has(a,'.located','离线点名');
 await a.click('#jump-chat');
 const index=await a.evaluate(()=>Object.keys(localStorage).filter(k=>k.startsWith('voxtower.chat.')).map(k=>localStorage[k]).join(''));
 assert(index.length>0 && !index.includes('离线点名')&&!index.includes('房管')&&!index.includes('综合'));
 await a.click('#leave');
 await a.goto(base+'/');
 await a.click('.bookmark button:first-child');
 await a.waitForSelector('#draft:enabled');
 await has(a,'#messages','离线普通消息');
 assert(!await a.isVisible('#jump-chat'));
 console.log('OK: device-specific read position, missed mentions, mute, catchup and private local index');
 await a.evaluate(()=>{
   window.notes=[];
   window.Notification=class {
     static permission='granted';
     constructor(title,options){window.notes.push({title,body:options.body})}
     close(){window.closedAlert=true}
   };
 });
 await inbox(a);
 assert(!(await a.isChecked('#notify-system')));
 await a.check('#notify-system');
 await a.waitForSelector('#notify-system:enabled');
 assert(await a.isChecked('#notify-system'));
 await a.click('#inbox-close');
 const visibility=hidden=>a.evaluate(hidden=>{
    Object.defineProperty(document,'hidden',{value:hidden,configurable:true});
    document.dispatchEvent(new Event('visibilitychange'));
 },hidden);
 await visibility(true);
 for(const text of ['后台无关消息','@房管 机密提示','@房管 重复提示']){
   await b.fill('#draft',text);await b.click('#send');await has(a,'#messages',text);
 }
 assert.deepEqual(await a.evaluate(()=>window.notes),[{title:'VoxTower',body:'有人提及或回复了你'}]);
 assert((await a.title()).includes('(2)'));
 await visibility(false);
 assert(await a.evaluate(()=>window.closedAlert));
 await inbox(a);
 await a.click('#inbox-read');
 assert(!(await a.title()).includes('(2)'));
 await a.uncheck('#notify-system');
 await a.click('#inbox-close');
 console.log('OK: simulated background notification opt-in, mentions only, throttling, privacy and read all');
 await a.click('#leave');
 a.once('dialog',d=>d.accept());
 await a.click('.bookmark button:last-child');
 await a.waitForSelector('.bookmark',{state:'detached'});
 assert.equal(await a.evaluate(()=>window.voxCredential('load',location.origin,'','')),'');
 console.log('OK: saved login after reload without admin, deletion verified');
}
main().catch(e=>{console.error(e.message.slice(0,250),e.stack.split('\n').filter(x=>x.includes('test-station.cjs')).slice(-2));process.exitCode=1})
 .finally(async()=>{if(browser)await browser.close();core?.kill()});
