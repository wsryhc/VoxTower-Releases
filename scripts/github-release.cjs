// GitHub distribution only. Authenticate with Git Credential Manager or GH_TOKEN.
// Only the exact named release files may be uploaded. Never push the workspace.
const {spawnSync}=require('node:child_process');
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const owner='wsryhc',repo='VoxTower-Releases',key=owner+'/'+repo;
const base='/repos/'+key;
const [mode,version]=process.argv.slice(2);
const tag='v'+version;
const apiHost='https://api.github.com',uploadHost='https://uploads.github.com';
function authentication(){
 if(process.env.GH_TOKEN)return process.env.GH_TOKEN;
 const r=spawnSync('git',['credential','fill'],{input:'protocol=https\nhost=github.com\nusername='+owner+'\n\n',encoding:'utf8',windowsHide:true,env:{...process.env,GIT_TERMINAL_PROMPT:'0',GCM_INTERACTIVE:'never'}});
 const token=r.stdout?.match(/^password=([^\r\n]+)/m)?.[1];
 if(r.status!==0||!token)throw Error('No authenticated GitHub session in Git Credential Manager');
 return token;
}
let auth;
async function api(route,{method='GET',body,optional=false,asset=false}={}){
 const data=body==null?undefined:asset?body:JSON.stringify(body);
 const r=await fetch((asset?uploadHost:apiHost)+route,{method,redirect:'error',headers:{Authorization:'Bearer '+auth,Accept:'application/vnd.github+json','User-Agent':'VoxTower-publisher','Content-Type':asset?'application/octet-stream':'application/json'},body:data,signal:AbortSignal.timeout(asset?1200000:45000)});
 if(optional&&r.status===404)return null;
 if(!r.ok){
  let msg=(await r.json().catch(()=>({}))).message;
  throw Error(method+' '+route+' HTTP '+r.status+' '+(msg||'').slice(0,200));
 }
 return r.json();
}
async function run(){
 auth=authentication();
 const user=await api('/user');
 if(user.login.toLowerCase()!==owner.toLowerCase())throw Error('GitHub identity does not match configured owner');
 const existing=await api(base,{optional:true});
 console.log('GitHub:',user.login,existing?'found '+existing.html_url:'distribution repository available');
 if(mode==='check')return;

 if(!existing||existing.private||existing.full_name!==key)throw Error('Expected public distribution repository');
 if(!/^\d{1,5}$/.test(version)||Number(version)<29)throw Error('Expected release number');
 await publish(existing);
}
async function publish(repository){
 if(repository.id!==1515019009||!['draft','publish'].includes(mode)||String(Number(version))!==version)throw Error('Unexpected repository or mode');
 const dir=path.resolve('dist','github-'+tag);
 const checked=spawnSync(process.execPath,['scripts/check-releases.cjs',dir],{stdio:'inherit'});
 if(checked.status!==0)throw Error('Local signature check failed');
 const files=['VoxTower-Windows.zip','VoxTower-Android.apk','VoxTower-Android-arm64-v8a.apk','VoxTower-Android-armeabi-v7a.apk','VoxTower-Android-x86_64.apk','VoxTower-Baota-linux-amd64.zip','VoxTower-Server-Windows-x64.zip','SELF-HOSTING.md','release.json'];
 if(Number(version)>=33)files.push('VoxTower-Setup-x64.exe','VoxTower-Web-V'+version+'.zip');
 if(Number(version)>=32)files.push('PLUGIN-DEVELOPMENT.md','VoxTower-Plugin-Examples.zip');
 if(Number(version)<31)throw Error('Expected V31+');
 const manifest=JSON.parse(Buffer.from(JSON.parse(fs.readFileSync(path.join(dir,'release.json'))).payload,'base64'));
 if(!Number.isSafeInteger(manifest.issued)||manifest.issued>Math.floor(Date.now()/1000)+300||manifest.issued<Math.floor(Date.now()/1000)-7*86400)throw Error('Restage with a current issuance time');
 const pass=spawnSync(process.execPath,['scripts/publish.cjs','community',String(manifest.issued)],{windowsHide:true});
 if(pass.status!==0||!pass.stdout?.length)throw Error('Signing public room pass failed');
 files.push('WSRYHC.voxpass');
 const read=name=>name==='WSRYHC.voxpass'?pass.stdout:fs.readFileSync(path.join(dir,name));
 if(JSON.parse(Buffer.from(JSON.parse(read('release.json')).payload,'base64')).version!==Number(version))throw Error('Wrong manifest version');
 const body=fs.readFileSync('scripts/release-notes.md','utf8');
 const source=spawnSync('git',['rev-parse','HEAD'],{encoding:'utf8',windowsHide:true}).stdout?.trim();
 if(!source||!body.startsWith('## V'+version+' ')||(await api(base+'/branches/main')).commit.sha!==source)throw Error('Check release notes and pushed main commit');
 // README is maintained in Git alongside the source, separately from the installer notes.
 let item=(await api(base+'/releases?per_page=100')).find(r=>r.tag_name===tag);
 if(!item){
  if(mode!=='draft')throw Error('Create release draft first');
  item=await api(base+'/releases',{method:'POST',body:{name:'VoxTower V'+version,tag_name:tag,target_commitish:source,body,draft:true,prerelease:false}});
 }
 const route=base+'/releases/'+item.id;
 if(item.draft&&item.target_commitish!==source)throw Error("Draft source differs from local commit");
 if(item.prerelease||item.assets.some(a=>!files.includes(a.name)))throw Error('Unexpected release contents');
 function verify(file,asset,bytes){
  const hash='sha256:'+crypto.createHash('sha256').update(bytes).digest('hex');
  if(!asset||asset.name!==file||asset.state!=='uploaded'||asset.size!==bytes.length||asset.digest!==hash)throw Error('Check asset '+file);
  console.log('Verified GitHub asset',file,asset.size);
 }
 for(const file of files){
  let asset=item.assets.find(a=>a.name===file);
  const bytes=read(file);
  if(!asset && mode==='draft'&&item.draft){
   console.log('Uploading',file);
   asset=await api(route+'/assets?name='+encodeURIComponent(file),{method:'POST',asset:true,body:bytes});
  }
  verify(file,asset,bytes);
 }
 if(mode==='publish'&&item.draft){
  const fresh=await api(route);
  if(!fresh.draft||fresh.tag_name!==tag||fresh.assets.length!==files.length)throw Error('Unexpected draft');
  for(const f of files)verify(f,fresh.assets.find(a=>a.name===f),read(f));
  item=await api(route,{method:'PATCH',body:{body,draft:false,make_latest:'true'}});
 }
 console.log(item.draft?'Draft ready':'Published',item.html_url);
}
run().catch(e=>{console.error(e.message,e.cause?.code||'');process.exitCode=1});
