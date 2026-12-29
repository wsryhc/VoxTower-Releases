// Run from the repository root with Node and sharp installed.
// Match the five white bars and violet tile of the existing VoxTower header.
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');
const root = path.resolve(__dirname, '../apps/client');
const res = 'android/app/src/main/res';
const write = (name, data) => {
  const file = path.join(root, name);
  fs.mkdirSync(path.dirname(file), {recursive:true});
  fs.writeFileSync(file, data);
};
const bars = [[26,53,75],[45,35,93],[64,21,107],[83,43,85],[102,55,73]]
  .map(([x,y,b]) => `M${x-5.5} ${y+5.5}a5.5 5.5 0 0 1 11 0V${b-5.5}a5.5 5.5 0 0 1 -11 0Z`).join('');
const mark = `<path d="${bars}" fill="#fff"/>`;
const svg = (mask=false) => `<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128">
<defs><linearGradient id="violet" x2="1" y2="1"><stop stop-color="#aca2ff"/><stop offset="1" stop-color="#6755e9"/></linearGradient></defs>
<rect width="128" height="128" rx="${mask?0:40}" fill="url(#violet)"/>
<g transform="${mask?'translate(14.08 14.08) scale(.78)':'translate(0 0)'}">${mark}</g></svg>`;
const raster = (size,mask=false) => sharp(Buffer.from(svg(mask)), {density:576})
  .resize(size,size).png().toBuffer();
async function generate(){
  write('assets/voxtower.svg',svg()+'\n');
  write('assets/voxtower.png',await raster(128));
  const sizes=[16,20,24,32,40,48,64,96,128,256];
  const head=Buffer.alloc(6+16*sizes.length);
  head.writeUInt16LE(1,2);head.writeUInt16LE(sizes.length,4);
  const entries=[head];
  let offset=head.length;
  for(const [i,size] of sizes.entries()){
    const bytes=await raster(size), at=6+16*i;
    head[at]=head[at+1]=size%256;
    head.writeUInt16LE(1,at+4);head.writeUInt16LE(32,at+6);
    head.writeUInt32LE(bytes.length,at+8);head.writeUInt32LE(offset,at+12);
    offset+=bytes.length;entries.push(bytes);
  }
  write('windows/runner/resources/app_icon.ico',Buffer.concat(entries));
  for(const [dpi,size] of Object.entries({mdpi:48,hdpi:72,xhdpi:96,xxhdpi:144,xxxhdpi:192})){
    write(`${res}/mipmap-${dpi}/ic_launcher.png`,await raster(size));
  }
  const ns='xmlns:android="http://schemas.android.com/apk/res/android"';
  function vector(scale){
    return `<vector ${ns} android:width="108dp" android:height="108dp" android:viewportWidth="128" android:viewportHeight="128">
    <group android:scaleX="${scale}" android:scaleY="${scale}" android:pivotX="64" android:pivotY="64">
        <path android:fillColor="#FFFFFF" android:pathData="${bars}" />
    </group>
</vector>\n`;
  }
  write(res+'/drawable/vox_mark.xml',vector(0.84));
  write(res+'/drawable/vox_mono.xml',vector(1.24)); // white status bar glyph
  write(res+'/drawable/vox_background.xml',`<shape ${ns} android:shape="rectangle">
    <gradient android:angle="315" android:startColor="#ACA2FF" android:endColor="#6755E9" />
</shape>\n`);
  for(const api of [26,33]){
    write(`${res}/mipmap-anydpi-v${api}/ic_launcher.xml`,`<adaptive-icon ${ns}>
    <background android:drawable="@drawable/vox_background" />
    <foreground android:drawable="@drawable/vox_mark" />
${api===33?'    <monochrome android:drawable="@drawable/vox_mark" />\n':''}</adaptive-icon>\n`);
  }
  write('web/favicon.png',await raster(32));
  for(const n of [192,512]){
    write(`web/icons/Icon-${n}.png`,await raster(n));
    write(`web/icons/Icon-maskable-${n}.png`,await raster(n,true));
  }
  const file='web/index.html';
  const html=fs.readFileSync(path.join(root,file),'utf8');
  // Inline the icon because deployed sites serve just index.html and voxtower.js.
  const badge=svg().replace('id="violet"','id="badge-home"').replace('#violet','#badge-home')
    .replace('width="128" height="128" viewBox','aria-hidden="true" viewBox').replaceAll('\n','');
  let index=0;
  const next=html.replace(/<link rel="icon"[^>]*>/,`<link rel="icon" type="image/svg+xml" href="data:image/svg+xml,${encodeURIComponent(svg())}">`)
    .replace(/(<div class="brand">\s*)<svg .*?<\/svg>/g,(_,start)=>start+(index++?badge.replaceAll('badge-home','badge-room'):badge))
    .replace(/\.brand>svg\{[^}]*\}/,'.brand>svg{width:34px;height:34px;flex:none}');
  if(index!==2)throw Error('Expected two app logos');
  write(file,next);
}
generate().catch(e=>{console.error(e);process.exitCode=1});
