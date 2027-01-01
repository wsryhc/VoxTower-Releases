const assert=require('node:assert/strict');
const {until}=require('./test-attachments.cjs');
const has=(p,sel,text)=>until(p,([s,t])=>[...document.querySelectorAll(s)].some(n=>n.textContent.includes(t)),[sel,text],{timeout:5500});
const send=async(p,body)=>{await p.fill('#draft',body);await p.click('#send')};
const tool=async(p,label)=>{
 await p.click('#chat-tools');
 await p.locator('#actions').getByText(label,{exact:true}).click();
};
const choose=async(p,body,label)=>{
 await p.locator('#messages p').filter({has:p.locator('.body-chat').filter({hasText:body})}).first().locator('.message-menu').click();
 await p.locator('#actions').getByText(label,{exact:true}).click({timeout:5500});
};
module.exports=async(a,b,c,select)=>{
 const kind=c?'station':'direct';
 if(c)await c.fill('#draft','保留草稿');
 await a.click('#at-chat');
 await a.locator('#actions').getByText(c?'@成员甲':'@阿岚',{exact:true}).click();
 const who=await a.inputValue('#draft');
 assert(who.startsWith('@'));
 await send(a,who+'晚上几点集合？');
 await has(b,'.mentioned','晚上几点集合');
 await choose(b,'晚上几点集合','回复');
 await send(b,'八点在大厅见');
 await has(a,'.quote-chat','晚上几点集合');
 await choose(a,'晚上几点集合','编辑');
 assert.equal(await a.innerText('#send'),'保存');
 await send(a,who+'今晚几点集合？');
 await has(b,'.quote-chat','今晚几点集合');
 if(!c){
   await choose(a,'八点在大厅见','本机置顶');
   await has(a,'.chat-meta','本机置顶');
   assert(!(await b.innerText('#messages')).includes('本机置顶'));
   await tool(a,'查看置顶');
   assert.equal(await a.locator('.body-chat').count(),1);
   await a.click('#jump-chat');
 }
 if(c){
   await choose(a,'八点在大厅见','置顶');
   await has(b,'.chat-meta','置顶');
   await tool(b,'查看置顶');
   await has(b,'.body-chat','八点在大厅见');
   assert.equal(await b.locator('.body-chat').count(),1);
   await b.click('#jump-chat');
   await has(c,'[data-name="频道测试"]','3');
   await select(c,'text','频道测试');
   await has(c,'#jump-chat','条未读');
   await c.click('#jump-chat');
   await c.waitForSelector('.located');
   await c.click('#jump-chat');
   await tool(c,'静音此频道');
   await select(c,'text','综合');
   await until(c,()=>document.querySelector('#draft').value==='保留草稿',null,{timeout:5000});
 }
 for(const [p,suffix] of [[a,'wide'],[b,'small']]){
    await p.screenshot({path:'.tools/chat17-'+kind+'-'+suffix+'.png'});
    assert(await p.evaluate(()=>document.documentElement.scrollWidth<=innerWidth));
 }
 await tool(a,'搜索消息');
 await a.fill('#find-chat','八点');
 await has(a,'.body-chat','八点在大厅见');
 assert.equal(await a.locator('.body-chat').count(),1);
 await a.click('.locate-chat');
 await has(a,'.located','八点在大厅见');
 await a.click('#jump-chat');
 a.once('dialog',d=>d.accept());
 await choose(a,'今晚几点集合','撤回');
 await has(b,'.removed-chat','消息已撤回');
 assert(!(await b.innerText('#messages')).includes('今晚几点集合'));
 console.log('OK: '+kind+' mentions, reply integrity, editing, search, recall and layout');
};
