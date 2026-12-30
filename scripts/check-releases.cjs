// Check the same release feed and verification code as the client.
const {spawnSync}=require('node:child_process');
const path=require('node:path');
const input=process.argv[2];
const args=input==='--mirror' ? [input] : input ? [path.resolve(input)] : [];
const result=spawnSync(process.env.DART_EXE||'dart',['check_release.dart',...args],{
 cwd:path.resolve(__dirname,'../apps/client'),stdio:'inherit',windowsHide:true
});
if(result.error) console.error('Set DART_EXE to the full Dart SDK executable path.');
process.exitCode=result.status??1;
