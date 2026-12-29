// node make-sounds.cjs [output.voxpack [mute.wav unmute.wav poke.wav]]
const fs=require('node:fs');
function click(hz){
 const count=2160,b=Buffer.alloc(44+count*2);
 b.write('RIFF');b.writeUInt32LE(b.length-8,4);b.write('WAVEfmt ',8);
 b.writeUInt32LE(16,16);b.writeUInt16LE(1,20);b.writeUInt16LE(1,22);
 b.writeUInt32LE(16000,24);b.writeUInt32LE(32000,28);
 b.writeUInt16LE(2,32);b.writeUInt16LE(16,34);b.write('data',36);b.writeUInt32LE(count*2,40);
 for(let i=0;i<count;i++){
   const shape=Math.min(1,i/80)*Math.exp(-6*i/count);
   b.writeInt16LE(Math.round(5000*shape*Math.sin(i*hz*Math.PI/8000)),44+i*2);
 }
 return b;
}
const data={};
['mute','unmute','poke'].forEach((key,i)=>{
 const file=process.argv[i+3];
 const b=file?fs.readFileSync(file):click([405,665,940][i]);
 data[key]=b.toString('base64');
});
fs.writeFileSync(process.argv[2]||'chimes.voxpack',JSON.stringify({api:1,kind:'sounds',name:'轻提示',data},null,2));
