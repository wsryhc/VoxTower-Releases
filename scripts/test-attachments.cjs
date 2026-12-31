const { setTimeout: wait } = require('node:timers/promises');
// Keep the server CSP active. Playwright waitForFunction evaluates strings in the page.
async function until(page,predicate,arg,{timeout=15000}={}){
  const end=Date.now()+timeout;
  do {
    if(await page.evaluate(predicate,arg)) return;
    await wait(80);
  } while(Date.now()<end);
  throw Error('Timeout: '+predicate.toString());
}

const fs=require('node:fs');
const assert=require('node:assert/strict');
const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=','base64');

async function choose(page,name,buffer,confirm=true){
 const picker=page.waitForEvent('filechooser');
 await page.click('#attach');
 await (await picker).setFiles({name,mimeType:'application/octet-stream',buffer});
 if(name==='图片.png')await until(page,()=>document.querySelector('#upload-image').naturalWidth===1);
 await page.click(confirm?'#upload-confirm':'#upload-cancel');
}
async function download(page,selector,buffer){
 const event=page.waitForEvent('download');
 await page.click(selector);
 const f=await event;
 assert(fs.readFileSync(await f.path()).equals(buffer),'file mismatch');
}
async function picture(from,to){
 const metadata=Buffer.from([0,0,0,4,101,88,73,102,71,80,83,0,0,0,0,0]);
 const tagged=Buffer.concat([png.subarray(0,33),metadata,png.subarray(33)]);
 await choose(from,'图片.png',tagged);
 await to.getByRole('button',{name:'预览',exact:true}).first().click();
 await until(to,()=>document.querySelector('#picture-image').naturalWidth===1);
 await download(to,'#picture-save',png);
 await to.click('#picture-close');
 await until(to,()=>!document.querySelector('#picture-image').hasAttribute('src'));
 assert(await to.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
 console.log('OK: opt-in picture preview, save and release');
}
async function direct(a,b){
 const bytes=require('node:crypto').randomBytes(1024*1024+135);
 await choose(a,'cancel.dat',bytes,false);
 await choose(a,'多段传输.bin',bytes);
 await b.waitForSelector('.attachment:has-text("多段传输")');
 assert(!(await b.innerText('#messages')).includes('cancel.dat'));
 assert.equal(await a.evaluate(()=>window.dataBytes),0);
 await b.click('.attachment button:has-text("接收")');
 await b.click('.attachment button:has-text("取消")');
 await b.waitForTimeout(200);
 const outgoing=await a.evaluate(()=>window.dataBytes);
 assert(outgoing>0 && outgoing<bytes.length);
 await download(b,'.attachment button:has-text("接收")',bytes);
 await a.click('.attachment button:has-text("停止共享")');
 await b.waitForSelector('.attachment:has-text("共享已结束")');
 if(process.env.VOX_MAX_FILE){
   const max=Buffer.alloc(10*1024*1024,0xbd);
   await choose(a,'limit.bin',max);
   await download(b,'.attachment:has-text("limit.bin") button:has-text("接收")',max);
   console.log('OK: 10 MiB exact bytes');
 }
 await picture(b,a);
 console.log('OK: temp P2P consent, cancellation, retry, byte comparison and withdrawal');
}
module.exports={until,choose,download,picture,direct,png};
