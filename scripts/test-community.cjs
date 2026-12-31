// Runs a disposable HTTPS-origin configuration on loopback with no public listeners.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const http=require('node:http'),crypto=require('node:crypto');
const cp=require('node:child_process');
const dir=fs.mkdtempSync(path.resolve('.tools','sponsor-test-'));
const dest=path.resolve(process.env.VOX_TEST_DIR||'dist/VoxTower-V38');
const privateKey=crypto.randomBytes(24).toString('hex');
const host=path.join(dir,'host.key');
fs.writeFileSync(host,privateKey,{mode:0o600});
const p=cp.spawn(path.join(dest,'client','voxtower-core.exe'),[
 '-listen','127.0.0.1:19683','-public','https://voice.wsryhc.top','-web',path.join(dest,'web'),
 '-host-key-file',host,'-stun','stun:127.0.0.1:19684'
],{windowsHide:true,stdio:['ignore','ignore','pipe']});
const origin='http://127.0.0.1:19683';
function get(url){return new Promise((resolve,reject)=>{
 http.get(origin+url,{headers:{'Accept-Encoding':'gzip'}},r=>{
 const parts=[];r.on('data',c=>parts.push(c));r.on('end',()=>resolve({status:r.statusCode,body:Buffer.concat(parts),headers:r.headers}));
 }).on('error',reject);
})}
async function main(){
 await new Promise((resolve,reject)=>{p.stderr.on('data',b=>{if(b.includes('listening'))resolve()});p.once('exit',()=>reject(Error('startup failed')))});
 const index=await get('/');
 assert.equal(index.status,200);
 assert(index.body.toString().includes('Web V38<'));
 const js='/'+index.body.toString().match(/voxtower\.js\?v=[a-f0-9]{12}/)[0];
 const start=Date.now();
 const pair=await Promise.all([get(js),get(js)]);
 const elapsed=(Date.now()-start)/1000;
 assert(pair.every(r=>r.status===200&&r.headers['content-encoding']==='gzip'&&r.headers['cache-control'].includes('immutable')));
 const bytes=pair[0].body.length*2;
 assert(elapsed>=(bytes-16384)/131072);
 console.log('V38 homepage bytes',index.body.length+bytes/2,'parallel JS seconds',elapsed,'shared rate Mbps',(8*bytes/elapsed/1e6).toFixed(2));
 assert.equal((await get('/WSRYHC.voxpass')).status,404);
 assert.equal((await get('/?vtRelease=manifest')).status,404);
}
const timeout=setTimeout(()=>{p.kill();process.exitCode=1},30000);
main().catch(e=>{console.error(e.message);process.exitCode=1}).finally(()=>{
 clearTimeout(timeout);p.kill();fs.unlinkSync(host);fs.rmdirSync(dir);
});
