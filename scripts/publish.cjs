// Run from the project root. Only the raw public key goes into client source.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const [mode,input,out]=process.argv.slice(2);
const dir=process.env.VOXTOWER_KEY_DIR||path.join(process.env.LOCALAPPDATA||require('node:os').homedir(),'VoxTower-Publisher');
const pem=path.join(dir,'publisher.pem');
const keyFile='apps/client/lib/publisher.dart';
if(mode==='init'){
 if(fs.existsSync(keyFile)&&!fs.existsSync(pem))throw Error('Restore your publisher key before signing');
 fs.mkdirSync(dir,{recursive:true,mode:0o700});
 if(!fs.existsSync(pem)){
  const {privateKey}=crypto.generateKeyPairSync('ed25519');
  fs.writeFileSync(pem,privateKey.export({type:'pkcs8',format:'pem'}),{flag:'wx',mode:0o600});
 }
}
const key=crypto.createPrivateKey(fs.readFileSync(pem));
if(key.asymmetricKeyType!=='ed25519')throw Error('Expected an Ed25519 key');
const x=crypto.createPublicKey(key).export({format:'jwk'}).x;
const pinned=Buffer.from(x,'base64url').toString('base64');
if(mode==='init'&&!fs.existsSync(keyFile))fs.writeFileSync(keyFile,"const publisherKey = '"+pinned+"';\n",{flag:'wx'});
if(!fs.readFileSync(keyFile,'utf8').includes("'"+pinned+"'"))throw Error('Publisher key mismatch');
function envelope(purpose,bytes){
 const msg=Buffer.concat([Buffer.from('VoxTower/'+purpose+'/1\0'),bytes]);
 const sig=crypto.sign(null,msg,key);
 if(!crypto.verify(null,msg,crypto.createPublicKey(key),sig))throw Error('Verification failed');
 return JSON.stringify({format:'vox-'+purpose+'-1',payload:bytes.toString('base64'),signature:sig.toString('base64')});
}
if(mode==='community'){
 const issued=input===undefined?Math.floor(Date.now()/1000):Number(input);
 if(!Number.isSafeInteger(issued)||issued<=0)throw Error('Invalid issuance time');
 const grant={origin:'https://voice.wsryhc.top',scope:'temporary:create',issued,expires:issued+180*86400};
 process.stdout.write(envelope('room-pass',Buffer.from(JSON.stringify(grant))));
}else if(mode==='pack'){
 const bytes=fs.readFileSync(input);
 const parsed=JSON.parse(bytes.toString());
 if(parsed.api!==1||!parsed.kind||bytes.length>1048576)throw Error('Invalid plugin');
 const result=envelope('pack',bytes);
 if(Buffer.byteLength(result)>1048576)throw Error('Signed file must fit 1 MiB');
 fs.writeFileSync(out,result);
}else if(mode==='release'){
 const version=Number(input);
 if(!Number.isSafeInteger(version)||version<31)throw Error('Invalid version');
 const manifest={version,issued:Math.floor(Date.now()/1000)};
 fs.mkdirSync(out,{recursive:true});
 const files={linuxServer:'VoxTower-Baota-linux-amd64.zip',windowsServer:'VoxTower-Server-Windows-x64.zip',guide:'SELF-HOSTING.md',windows:'VoxTower-Windows.zip',android:'VoxTower-Android.apk'};
 if(version>=33)Object.assign(files,{windowsSetup:'VoxTower-Setup-x64.exe',web:'VoxTower-Web-V'+version+'.zip'});
 if(version>=32)Object.assign(files,{pluginGuide:'PLUGIN-DEVELOPMENT.md',pluginExamples:'VoxTower-Plugin-Examples.zip'});
 for(const abi of ['arm64-v8a','armeabi-v7a','x86_64'])files[abi]='VoxTower-Android-'+abi+'.apk';
 for(const [name,f] of Object.entries(files)){
  const file=path.join(name==='guide'?'deploy':(process.argv[5]||'dist'),f);
  const bytes=fs.readFileSync(file);
  manifest[name]={size:bytes.length,sha256:crypto.createHash('sha256').update(bytes).digest('hex')};
  fs.copyFileSync(file,path.join(out,f));
 }
 fs.writeFileSync(path.join(out,'release.json'),envelope('release',Buffer.from(JSON.stringify(manifest))));
}else if(mode!=='init')throw Error('Use init, pack or release');
