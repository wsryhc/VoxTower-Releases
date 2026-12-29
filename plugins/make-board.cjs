// node make-board.cjs output.voxpack first.wav second.wav
const fs=require('node:fs');
const path=require('node:path');
const [output,...paths]=process.argv.slice(2);
if(!output||!output.endsWith('.voxpack')||paths.length>12)throw Error('Specify an output.voxpack and up to 12 WAV files');
const data=Object.create(null);
if(!paths.length){
 const tones=JSON.parse(fs.readFileSync(path.join(__dirname,'chimes.voxpack'),'utf8')).data;
 Object.assign(data,{'收到':tones.unmute,'集合':tones.poke,'暂停':tones.mute});
}
for(const f of paths){
 const title=path.basename(f,path.extname(f));
 if(!/\.wav$/i.test(f)||fs.statSync(f).size>1048576||!title.trim()||[...title].length>32||Object.hasOwn(data,title))throw Error('Check the WAV file name and size');
 data[title]=fs.readFileSync(f).toString('base64');
}
const pack=JSON.stringify({api:1,kind:'soundboard',name:paths.length?'我的频道音效':'组队信号',data});
if(Buffer.byteLength(pack)>1048576)throw Error('Pack exceeds 1 MiB');
fs.writeFileSync(output,pack,{flag:'wx'});
