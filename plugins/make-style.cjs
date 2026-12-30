// node make-style.cjs style.json my-theme.voxpack
// Asset paths are relative to the manifest, never fetched over the network.
const fs = require('node:fs');
const path = require('node:path');
const [source, dest] = process.argv.slice(2);
if (!source || !dest?.endsWith('.voxpack')) throw Error('用法 node make-style.cjs style.json my-theme.voxpack');
const {name, kind, data} = JSON.parse(fs.readFileSync(source, 'utf8').replace(/^\uFEFF/, ''));
const icons = new Set('settings plugins channel menu members attach send soundboard speaker mic leave addServer joinRoom createRoom favorite profile chat appearance next connect voiceChannel textChannel tempRoom account admin sortChannels newChannel channelSettings deleteChannel linkedText exitVoice member speaking more retry arrival departure invite qr quick mention search pushToTalk input output keyboard install file pin'.split(' '));
const colors = new Set('background panel accent text speaking'.split(' '));
const ranges = {position:[0,100], shade:[15,85], blur:[0,16], sidebar:[20,100], members:[20,100], chat:[0,100], bubble:[0,100]};
const icon = kind === 'icons';
if ((!icon && kind !== 'theme') || typeof name !== 'string' || !name.trim() || [...name].length > 32 ||
    !data || !Object.keys(data).length || Array.isArray(data)) throw Error('请检查类型、名称和内容');
for (const [key, value] of Object.entries(data)) {
  if (icon ? icons.has(key) : ['desktop','mobile'].includes(key)) {
    if (typeof value !== 'string' || /^(?:[a-z]+:|[\\/])|(?:^|[\\/])\.\.(?:$|[\\/])/i.test(value) ||
        !(icon ? /\.png$/i : /\.(png|webp|jpe?g)$/i).test(value)) throw Error('请使用同目录内的图片文件名 ' + key);
    const file = path.join(path.dirname(source),value);
    if (fs.statSync(file).size > (icon ? 32768 : 614400)) throw Error('图片过大 ' + key);
    data[key] = fs.readFileSync(file).toString('base64');
  } else if (!icon && colors.has(key) && /^#[a-f0-9]{6}$/i.test(value)) {
    const light = value.slice(1).match(/../g).reduce((sum,v,i)=>{
      const x=parseInt(v,16)/255;
      return sum + [.2126,.7152,.0722][i] * (x<=.04045?x/12.92:((x+.055)/1.055)**2.4);
    },0);
    if (['panel','background'].includes(key) ? light>.12 : light<(key==='text' ? .65 : .35)) throw Error('颜色亮度不合适 ' + key);
  } else if (!icon && Object.hasOwn(ranges,key) && /^\d+$/.test(value) &&
             +value>=ranges[key][0] && +value<=ranges[key][1]) {
    data[key] = String(value);
  } else throw Error('不支持的属性或数值 ' + key);
}
const pack=JSON.stringify({api:1,kind,name,data},null,2);
if (Buffer.byteLength(pack)>1048576) throw Error('完整文件超过 1 MiB，请压缩图片');
fs.writeFileSync(dest,pack,{flag:'wx'});
console.log('已生成 ' + dest + '，请在客户端安装预览，确认图片格式和尺寸。');
