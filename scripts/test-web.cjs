// Run after Build-Web.ps1 with Node 22+ and Playwright available.
// Only loopback traffic and fake microphones are used.
const { chromium } = require('playwright');
const { spawn } = require('node:child_process');
const { once } = require('node:events');
const assert = require('node:assert/strict');
const { setTimeout: wait } = require('node:timers/promises');
const path = require('node:path');

const { until } = require('./test-attachments.cjs');

async function main() {
  // The optional public test uses a loopback-only HTTPS proxy and a disposable
  // local credential. Chrome only trusts the generated test certificate key.
  const publicTest = process.env.VOX_PUBLIC_TEST === '1';
  const base = publicTest ? 'https://127.0.0.1:18443' : 'http://127.0.0.1:18547';
  const listen = publicTest ? '127.0.0.1:18987' : '127.0.0.1:18547';
  const options = [], chromeArgs = [];
  let hostKey;
  if(publicTest) {
    const fs = require('node:fs'), crypto = require('node:crypto');
    const folder = '.tools/node-public-test/';
    const cert = new crypto.X509Certificate(fs.readFileSync(folder+'test.crt'));
    const fp = crypto.createHash('sha256').update(cert.publicKey.export({format:'der',type:'spki'})).digest('base64');
    chromeArgs.push('--ignore-certificate-errors-spki-list='+fp);
    hostKey = fs.readFileSync(folder+'host.key','utf8').trim();
    options.push('-public',base,'-host-key-file',folder+'host.key','-stun-port','18478');
  }
  const dir = process.argv[2] || 'apps/client/build/site';
  const core = spawn(path.resolve(process.env.VOX_TEST_CORE||'dist/voxtower-core.exe'),
    ['-listen', listen, '-web', dir, ...options], { windowsHide: true });
  core.stderr.pipe(process.stderr);
  let browser, host;
  try {
    await once(core, 'spawn');
    browser = await chromium.launch({ channel:'chrome',headless:true,
      args:['--use-fake-device-for-media-stream','--use-fake-ui-for-media-stream','--mute-audio',...chromeArgs] });
    assert.equal(core.exitCode,null,'test port must be available');
    const blocked = new Set();
    const errors = [];
    host = new WebSocket(base.replace(/^http/,'ws')+'/v1/events');
    const code = await new Promise((resolve,reject)=>{
      const timer=setTimeout(()=>reject(Error('host timed out')),5000);
      host.onerror=()=>{clearTimeout(timer);reject(Error('host websocket failed'))};
      host.onopen=()=>host.send(JSON.stringify({type:'create',name:'房主',hostKey}));
      host.onmessage=({data})=>{
        const msg=JSON.parse(data);
        if(msg.type==='created'){ clearTimeout(timer); resolve(msg.invite); }
        if(msg.type==='request')host.send(JSON.stringify({type:'accept',to:msg.id}));
        if(msg.type==='error') reject(Error(msg.code));
      };
    });
    const clients=[];
    for(const [nick,width,height] of [['小满',1110,720],['阿岚',360,760]]){
      const page=await browser.newPage({viewport:{width,height}});
      const initial = publicTest ? 'http://127.0.0.1:18987' : 'http://localhost:18547';
      clients.push(page);
      page.setDefaultTimeout(12000);
      page.on('pageerror',e=>{errors.push(e.message);console.error(e.message.slice(0,200))});
      await page.route('**/*',route=>{
        const u=new URL(route.request().url());
        if(u.protocol.startsWith('http')&&u.origin!==base&&u.origin!==initial){blocked.add(u.hostname);return route.abort()}
        return route.continue()
      });
      await page.addInitScript(()=>{
        window.dataBytes=0;
        const original=RTCDataChannel.prototype.send;
        RTCDataChannel.prototype.send=function(data){
          if(typeof data!=='string' && new Uint8Array(data)[0]===1) window.dataBytes+=data.byteLength;
          return original.call(this,data);
        };
        window.sockets=[];
        window.WebSocket=new Proxy(window.WebSocket,{
          construct(ctor,args){
            const socket=new ctor(...args);
            window.sockets.push(socket);
            return socket;
          }
        });
        window.links=[];
        window.RTCPeerConnection=new Proxy(window.RTCPeerConnection,{
          construct(ctor,args){
            const pc=new ctor(...args);
            window.links.push(pc);
            return pc;
          }
        });
      });
      if (nick === '小满') {
        let exposed=false;
        page.on('request',r=>{if(r.url().split('#')[0].includes(code))exposed=true});
        await page.goto(initial);
        await page.waitForSelector('#home:visible');
        assert(!await page.isVisible('#entry'));
        if(process.env.VOX_SCREENSHOTS)await page.screenshot({path:'.tools/home15.png'});
        await page.click('#open-room');
        await until(page,()=>!document.querySelector('#join').disabled);
        await page.fill('#link','http://voice.example/#invite='+code);
        await page.click('#join');
        assert((await page.innerText('#error')).includes('HTTPS'));
        await page.fill('#link','https://192.168.1.1:8788/#invite='+code+'&pin='+'x'.repeat(43));
        await page.click('#join');
        assert((await page.innerText('#error')).includes('局域网'));
        await page.fill('#link',base+'/#invite='+code);
        assert.equal(await page.innerText('#join'),'前往邀请站点');
        assert((await page.innerText('#site')).includes(base));
        page.once('dialog',dialog=>dialog.dismiss());
        await page.click('#join');
        assert.equal(new URL(page.url()).origin,initial);
        page.once('dialog',dialog=>dialog.accept());
        await Promise.all([page.waitForURL(url=>url.origin===base),page.click('#join')]);
        await until(page,()=>!document.querySelector('#join').disabled);
        assert(!exposed);
        console.log('OK: cross-site invite, cancel/confirm, LAN pin and HTTP protections');
      } else {
        await page.goto(base+'/#invite='+code);
      }
      assert.equal(await page.innerText('.build'),'Web V39');
      assert.equal(await page.isVisible('#probe'), publicTest);
      if (publicTest && nick === '小满') {
        await page.click('#probe');
        await until(page,()=>!document.querySelector('#probe').disabled);
        const info = await page.innerText('#probe-info');
        console.log(info);
        assert.match(info,/^WSS 正常，(已通过|未发现)/);
      }
      await page.uncheck('#mic');
      assert(await page.isVisible('#quick-headset'));
      assert(await page.isDisabled('#quick-headset'));
      await page.check('#mic');
      await until(page,()=>!document.querySelector('#join').disabled);
      assert.equal(new URL(page.url()).hash,'');
      assert.equal(await page.locator('#link').inputValue(),base+'/#invite='+code);
      await page.click('#preview-room');
      await until(page,()=>document.querySelector('#preview-info').textContent.includes('房主 房主'));
      assert.match(await page.innerText('#preview-info'), /\/ 5 人/);
      assert.equal(await page.evaluate(()=>window.links.length),0);
      await page.fill('#nick',nick);
      await wait(200);
      const measures=await page.evaluate(()=>{
        const entries=performance.getEntriesByType('resource');
        return { paint:performance.getEntriesByName('first-contentful-paint')[0]?.startTime,
          bytes:[...entries,...performance.getEntriesByType('navigation')].reduce((sum,e)=>sum+e.transferSize,0),
          files:entries.filter(e=>e.transferSize>0).map(e=>new URL(e.name).pathname),
          color:getComputedStyle(document.querySelector('#nick')).color,
          overflow:document.documentElement.scrollWidth>innerWidth };
      });
      console.log(width,measures);
      assert(!measures.overflow && measures.bytes>0 && measures.bytes<580000);
      assert(!measures.files.some(x=>/\.(wasm|woff2?|ttf)$/.test(x)));
      if(process.env.VOX_SCREENSHOTS)await page.screenshot({path:'.tools/lobby15-'+width+'.png'});
      if(nick==='小满'){
        await page.click('#setup');
        await page.click('#devices');
        await until(page,()=>!document.querySelector('#devices').disabled && document.querySelector('#input-device').options.length>=2);
        await page.selectOption('#input-device',{index:1});
        await page.click('#record');
        await page.waitForSelector('#sample:visible',{timeout:7500});
        assert((await page.getAttribute('#sample','src')).startsWith('blob:'));
        await page.click('#apply');
        await page.waitForSelector('#sound-panel',{state:'hidden'});
        assert((await page.evaluate(()=>JSON.parse(localStorage.getItem('voxtower.settings.v1')).input)).length>0);
        assert.equal(await page.getAttribute('#sample','src'),null);
        console.log('OK: device selection and temporary sample cleared');
      }
      await page.click('#quick-headset');
      assert.equal(await page.getAttribute('#quick-headset','aria-pressed'),'true');
      await page.click('#quick-clear');
      await page.click('#join');
      await page.waitForSelector('#room:visible');
    }
    if(process.env.VOX_FIVE === '1'){
      // A signalling-only host and four real browser guests, with six guest-to-guest links.
      for(const nick of ['星河','林野']){
        const page=await browser.newPage({viewport:{width:420,height:820}});
        clients.push(page);
        page.on('pageerror',e=>errors.push(e.message));
        await page.goto(base+'/#invite='+code);
        await page.fill('#nick',nick);
        await page.check('#mic');
        await page.click('#join');
        await page.waitForSelector('#room:visible');
      }
      for(const page of clients){
        await until(page,()=>document.querySelector('#count').textContent.includes('5 / 5'));
        await until(page,()=>document.querySelector('#summary').textContent.includes('3 / 4'));
      }
      const last=clients.at(-1);
      await last.fill('#draft','五人房联调');
      await last.click('#send');
      for(const page of clients)await until(page,()=>document.querySelector('#messages').textContent.includes('五人房联调'));
      assert.deepEqual(errors,[]);
      await last.click('#leave');
      await until(clients[0],()=>document.querySelector('#presence-summary').textContent.includes('林野 离开了临时房'));
      console.log('OK: 5/5 including host, four guest browsers, six live guest links, fifth member chat');
      return;
    }
    const [a,b]=clients;
    await a.waitForSelector('#presence:visible');
    assert.match(await a.innerText('#presence-summary'),/加入了临时房/);
    await a.click('#presence');
    assert.equal((await a.innerText('#presence-items')).split('\n').length,1);
    await a.click('#presence-panel button');
    assert.equal(await b.isVisible('#presence'),false);
    for(const page of clients){
      await until(page,()=>!document.querySelector('#draft').disabled);
      await until(page,()=>[...document.querySelectorAll('audio')].some(e=>e.srcObject?.getAudioTracks().length));
      assert.equal(await page.innerText('#mute'),'开麦');
      await page.click('#mute');
      assert.equal(await page.innerText('#mute'),'静音');
      await page.waitForSelector('#members .self-voice.talking',{state:'attached'});
      await page.click('#mute');
      assert.equal(await page.locator('#members .self-voice.talking').count(),0);
      await page.click('#mute');
    }
    for(const [page,text] of [[a,'你好，听得见吗？'],[b,'可以！<b>测试</b>'],[b,'可以！<b>测试</b>']]){
      await page.fill('#draft',text);
      await page.click('#send');
    }
    for(const page of clients){
      await until(page,()=>document.querySelectorAll('#messages p').length===3);
      assert((await page.innerText('#messages')).includes('可以！<b>测试</b>'));
      assert((await page.innerText('#messages')).includes('你好，听得见吗？'));
      assert(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
      if(process.env.VOX_SCREENSHOTS)await page.screenshot({path:'.tools/chat15-'+page.viewportSize().width+'.png'});
    }
    for(const p of clients)await p.click('#mixer');
    if(process.env.VOX_SCREENSHOTS)await b.screenshot({path:'.tools/smallsettings15.png'});
    async function mode(page, value) {
      await page.click('#room-setup');
      await page.click('#profile-choices [data-value="'+value+'"]');
      assert.equal(await page.inputValue('#profile'),value);
      await page.click('#apply');
      await page.waitForSelector('#sound-panel',{state:'hidden',timeout:5000});
    }
    async function checkInput(page, echo, noise, enabled){
      await until(page,([echo,noise,enabled])=>{
        const pc=window.links.find(p=>p.connectionState==='connected');
        const track=pc?.getSenders().find(s=>s.track?.kind==='audio')?.track;
        if(!track || track.enabled!==enabled || track.readyState!=='live')return false;
        const settings=track.getSettings();
        return settings.echoCancellation===echo && settings.noiseSuppression===noise &&
          settings.autoGainControl===noise;
      },[echo,noise,enabled]);
    }
    // Verify the first ordinary call uses the gate, then return to the raw
    // microphone to inspect its browser capture constraints below.
    await until(a,()=>document.querySelector('#gate').checked && !document.querySelector('#gate').disabled);
    await a.uncheck('#gate');
    await a.waitForSelector('#gate:enabled');
    const storedGate=await a.evaluate(()=>JSON.parse(localStorage.getItem('voxtower.settings.v1')));
    assert.equal(storedGate.gate,false);
    assert.equal(storedGate.gateManual,true);
    await checkInput(a,true,false,true);
    await b.click('[data-tab="1"]');
    await until(b,()=>document.querySelector('#output-device').options.length>=2);
    const sink=await b.locator('#output-device option').nth(1).getAttribute('value');
    await b.selectOption('#output-device',sink);
    await until(b,id=>!document.querySelector('#output-device').disabled &&
      [...document.querySelectorAll('#audio-output audio')].some(a=>a.srcObject && a.sinkId===id),sink);
    await b.focus('#volume');
    for(let i=0;i<10;i++)await b.keyboard.press('ArrowRight');
    await until(b,()=>document.querySelector('#volume-label').textContent==='200%');
    await until(b,()=>document.querySelector('#level').value>0);
    assert(await b.evaluate(()=>[...document.querySelectorAll('#audio-output audio')].some(a=>a.srcObject && a.muted)));
    await b.click('#reset-volume');
    await until(b,()=>document.querySelector('#volume-label').textContent==='100%');
    assert(await b.evaluate(()=>[...document.querySelectorAll('#audio-output audio')].every(a=>!a.muted && a.volume===1)));
    console.log('OK: receive meter, boosted playback and normal playback');
    await b.selectOption('#output-device','');
    await until(b,()=>[...document.querySelectorAll('#audio-output audio')].every(a=>a.sinkId===''));
    console.log('OK: selected audio output and reset');
    await mode(a,'headset');
    await checkInput(a,false,false,true);
    await a.bringToFront();
    await a.locator('#mic-gain').fill('400');
    await until(a,()=>!document.querySelector('#mic-gain').disabled && document.querySelector('#gain-label').textContent==='400%');
    await until(a,()=>document.querySelector('#send-level').value>0);
    assert.equal(await a.evaluate(()=>JSON.parse(localStorage.getItem('voxtower.settings.v1')).gain),400);
    await a.click('#close-settings');await a.click('#mute');await a.click('#mixer');
    await mode(a,'noise');
    assert.equal(await a.innerText('#send-text'),'已静音');
    assert.equal(await a.innerText('#gain-label'),'400%');
    assert(await a.evaluate(()=>window.links.filter(pc=>pc.connectionState==='connected').every(pc=>!pc.getSenders()[0].track.enabled)));
    await a.click('#reset-gain');
    await until(a,()=>document.querySelector('#gain-label').textContent==='100%');
    console.log('OK: mic gain, muted mode change, reset');
    await checkInput(a,true,true,false);
    await a.click('#close-settings');await a.click('#mute');await a.click('#mixer');
    await a.click('#room-setup');
    await a.selectOption('#input-device','');
    await a.click('#apply');
    await a.waitForSelector('#sound-panel',{state:'hidden'});
    await checkInput(a,true,true,false);
    assert.equal(await a.innerText('#mute'),'开麦');
    await a.click('#close-settings');
    await a.fill('#draft','切换音轨后继续聊天');
    await a.click('#send');
    await until(b,()=>document.querySelector('#messages').textContent.includes('切换音轨后继续聊天'));
    console.log('OK: live track replacement, mute retained, chat intact');
    await a.click('#mixer');
    await a.check('#gate');
    await a.waitForSelector('#gate:enabled');
    assert(await a.isChecked('#gate'));
    await a.uncheck('#gate');
    await a.waitForSelector('#gate:enabled');
    assert(!(await a.isChecked('#gate')));
    await a.click('[data-tab="2"]');
    await a.selectOption('#key-0','120');
    assert.equal(await a.inputValue('#key-0'),'119');
    await a.selectOption('#key-0','117');
    assert.equal(await a.locator('#manifest').count(),0);
    await a.click('[data-tab="0"]');
    const power=await a.evaluate(async()=>{
      const c=new OfflineAudioContext(1,96000,48000);
      const node=await window.voxGate(c,false,2);
      const src=c.createBufferSource(), buf=c.createBuffer(1,96000,48000);
      const x=buf.getChannelData(0);
      let seed=31;
      for(let i=0;i<x.length;i++){seed=(Math.imul(seed,1664525)+1013904223)>>>0;x[i]=(seed/4294967296-.5)*.08}
      src.buffer=buf;src.connect(node).connect(c.destination);src.start();
      const output=(await c.startRendering()).getChannelData(0);
      let a=0,b=0;
      for(let i=48000;i<x.length;i++){a+=x[i]*x[i];b+=output[i]*output[i]}
      return b/a;
    });
    assert(power>0 && power<0.9,'worklet must attenuate synthetic noise, got '+power);
    console.log('Real worklet synthetic noise dB',10*Math.log10(power));
    await a.click('#noise-choices [data-value="2"]');
    await a.waitForSelector('#noise-mode:enabled',{state:'attached'});
    assert((await a.innerText('#noise-status')).includes('RNNoise'));
    console.log(await a.innerText('#noise-status'));
    await a.check('#gate');
    await a.waitForSelector('#gate:enabled');
    await a.uncheck('#gate');
    await a.waitForSelector('#gate:enabled');
    await a.click('#noise-choices [data-value="1"]');
    await a.waitForSelector('#noise-mode:enabled',{state:'attached'});
    if(process.env.VOX_SCREENSHOTS)await a.screenshot({path:'.tools/settings15.png'});
    await a.click('#noise-choices [data-value="0"]');
    await a.waitForSelector('#noise-mode:enabled',{state:'attached'});
    for(const p of clients)await p.click('#close-settings');
    assert.equal(await a.innerText('#mute'),'开麦');
    await a.click('#pad-open');
    assert(await a.isDisabled('#pad-tab'));
    await a.click('#pad-close');
    await a.click('#mute');
    await a.click('#pad-open');
    const wav=Buffer.alloc(44+48000*2*3);
    wav.write('RIFF');wav.writeUInt32LE(wav.length-8,4);wav.write('WAVEfmt ',8);
    wav.writeUInt32LE(16,16);wav.writeUInt16LE(1,20);wav.writeUInt16LE(1,22);
    wav.writeUInt32LE(48000,24);wav.writeUInt32LE(96000,28);
    wav.writeUInt16LE(2,32);wav.writeUInt16LE(16,34);wav.write('data',36);
    wav.writeUInt32LE(wav.length-44,40);
    for(let i=44;i<wav.length;i+=2)wav.writeInt16LE((i%16-8)*100,i);
    await a.setInputFiles('#pad-file',{name:'fixture.wav',mimeType:'audio/wav',buffer:wav});
    await a.click('#pad-list button:first-child');
    await until(a,()=>document.querySelector('#pad-note').textContent==='正在发送音效');
    await a.click('#pad-stop');
    await a.setInputFiles('#pad-file','plugins/board-signed.voxpack');
    await until(a,()=>document.querySelector('#pad-note').textContent.includes('签名已验证'));
    await until(a,()=>document.querySelector('#pad-list').textContent.includes('集合'));
    assert.equal(await a.locator('#pad-list .row').count(),4);
    await a.evaluate(()=>{document.querySelector('#trusted-packs').checked=true;});
    await a.setInputFiles('#pad-file','plugins/board.voxpack');
    await until(a,()=>document.querySelector('#pad-note').textContent.includes('已阻止未签名'));
    assert.equal(await a.locator('#pad-list .row').count(),4);
    await a.evaluate(()=>{document.querySelector('#trusted-packs').checked=false;});
    a.once('dialog',d=>d.accept());
    await a.setInputFiles('#pad-file','plugins/night.voxpack');
    await until(a,()=>document.querySelector('#pad-note').textContent.includes('有效频道音效包'));
    assert.equal(await a.locator('#pad-list .row').count(),4);
    console.log('OK: soundboard pack import and wrong type rejected');
    await a.waitForSelector('#mic-gain:enabled',{state:'attached'});
    await a.evaluate(()=>{
      window.fixtureDisplay=async (kind)=>{
        const c=document.createElement('canvas'),track=c.captureStream(1).getVideoTracks()[0];
        track.getSettings=()=>({displaySurface:kind});
        const ctx=window.testCtx??=new AudioContext();
        const dest=ctx.createMediaStreamDestination();
        window.tabFixture=new MediaStream([track,...dest.stream.getAudioTracks()]);
        return window.tabFixture;
      };
      navigator.mediaDevices.getDisplayMedia=()=>window.fixtureDisplay('monitor');
    });
    await a.click('#pad-tab');
    await until(a,()=>document.querySelector('#pad-note').textContent.includes('仅选择'));
    assert(await a.evaluate(()=>window.tabFixture.getTracks().every(t=>t.readyState==='ended')));
    await a.evaluate(()=>navigator.mediaDevices.getDisplayMedia=()=>window.fixtureDisplay('browser'));
    await a.click('#pad-tab');
    await until(a,()=>document.querySelector('#pad-note').textContent==='正在分享标签页声音');
    assert(await a.evaluate(()=>window.links.every(pc=>pc.getSenders().every(x=>x.track?.kind!=='video'))));
    await a.click('#pad-close');
    await a.click('#mute');
    await until(a,()=>window.tabFixture.getTracks().every(t=>t.readyState==='ended'));
    assert.equal(await a.innerText('#pad-open'),'音效板');
    console.log('OK: WAV, tab-only sharing, video exclusion, mute cleanup');
    await a.click('#mixer');
    await a.selectOption('#key-3','118',{force:true});
    await a.click('#close-settings');
    await a.keyboard.press('F7');
    assert.equal(await a.innerText('#pad-open'),'音效板');
    await a.click('#mute');
    await a.keyboard.press('F7');
    await until(a,()=>document.querySelector('#pad-open').textContent==='停止混音');
    await a.click('#mute');
    console.log('OK: signed audio pack, sound key and mute protection');
    await a.keyboard.press('F10');
    assert.equal(await a.getAttribute('#speaker','aria-pressed'),'true');
    await a.keyboard.press('F10');
    assert.equal(await a.getAttribute('#speaker','aria-pressed'),'false');
    await a.click('#ptt');
    await a.keyboard.press('F9');
    await a.keyboard.down('F6');
    assert.equal(await a.innerText('#mute'),'解除静音');
    await a.keyboard.up('F6');
    await a.keyboard.press('F9');
    console.log('OK: shortcut rebinding, mic lock, output mute and local AI');
    await a.keyboard.down('F6');
    assert.equal(await a.innerText('#mute'),'松开静音');
    await a.keyboard.up('F6');
    assert.equal(await a.innerText('#mute'),'按住说话');
    await b.click('#people-menu');
    await b.click('.user-volume');
    await b.click('#volume-cancel');
    await a.click('.user-volume');
    await a.locator('#personal').fill('35');
    await a.click('#volume-save');
    await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.volume===0.35));
    await a.click('.user-volume',{button:'right'});
    a.once('dialog',d=>d.accept('测试直连提醒'));
    await a.locator('#actions').getByText('戳一戳').click();
    await until(b,()=>document.querySelector('#poke-body').textContent==='测试直连提醒');
    await b.click('#poke-dismiss');
    await a.click('.user-volume');
    await a.click('#personal-mute');
    await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.srcObject&&e.volume===0));
    await a.click('.user-volume');
    await a.click('#personal-mute');
    await until(a,()=>[...document.querySelectorAll('audio')].every(e=>!e.srcObject||e.volume===0.35));
    await a.click('.user-volume');
    await a.click('#personal-reset');
    await until(a,()=>[...document.querySelectorAll('audio')].every(e=>!e.srcObject||e.volume===1));
    console.log('OK: push to talk and individual volume, mute restore and reset');
    await require('./test-chat.cjs')(a,b);
    await require('./test-attachments.cjs').direct(a,b);
    const transcript=()=>a.locator('#messages p').evaluateAll(rows=>rows.map(row=>row.querySelector('.attachment span')?.textContent??row.textContent));
    const before=await transcript();
    await a.click('.user-volume');
    await a.locator('#personal').fill('35');
    await a.click('#volume-save');
    await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.volume===0.35));
    await a.evaluate(()=>window.sockets.filter(s=>s.readyState===1).at(-1).close(4001,'test disconnect'));
    await until(a,()=>document.querySelector('#notice').textContent.includes('已恢复'),null,{timeout:10000});
    await Promise.all(clients.map(p=>until(p,()=>!document.querySelector('#draft').disabled)));
    assert.deepEqual(await transcript(),before);
    assert((await a.innerText('#messages')).includes('共享已结束'));
    await until(a,()=>[...document.querySelectorAll('audio')].some(e=>e.srcObject&&e.volume===0.35),null,{timeout:6000});
    assert(await a.evaluate(()=>window.links.filter(pc=>pc.connectionState==='connected').every(pc=>pc.getSenders().every(s=>!s.track?.enabled))));
    await a.fill('#draft','恢复后的新消息');
    await a.click('#send');
    await until(b,()=>document.querySelector('#messages').textContent.includes('恢复后的新消息'));
    assert.equal(await b.isVisible('#presence'),false);
    await a.click('#presence');
    assert.equal((await a.innerText('#presence-items')).split('\n').length,1);
    await a.click('#presence-panel button');
    console.log('OK: invitation preview, resume, microphone muted and chat restored');
    host.close();
    await Promise.all(clients.map(p=>p.waitForSelector('#error:visible')));
    for(const p of clients)assert.equal(await p.innerText('#messages'),'');
    await a.evaluate(()=>{
      const key='voxtower.settings.v1';
      const saved=JSON.parse(localStorage.getItem(key));
      Object.assign(saved,{input:'missing-input',inputLabel:'USB mic',output:'missing-output',outputLabel:'USB phones',profile:'headset'});
      localStorage.setItem(key,JSON.stringify(saved));
    });
    const alert=a.waitForEvent('dialog');
    const reloading=a.reload();
    const missing=await alert;
    assert.match(missing.message(),/USB mic/);
    assert.match(missing.message(),/USB phones/);
    await missing.accept();
    await reloading;
    assert.equal(await a.getAttribute('#quick-headset','aria-pressed'),'true');
    assert.equal(await a.evaluate(()=>JSON.parse(localStorage.getItem('voxtower.settings.v1')).input),'missing-input');
    console.log('OK: stored device warning and retention, saved profile, local activity');
    assert.deepEqual(errors,[]);
    assert(!blocked.has('fonts.gstatic.com'));
    console.log('OK: offline lobby, approval, audio tracks, Chinese chat, cleanup');
  } finally {
    host?.close();
    if(browser)await browser.close();
    core.kill();
  }
}
main().catch(e=>{console.error(e);process.exitCode=1});
