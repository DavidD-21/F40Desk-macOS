// Offline DOM fixture. No modem, account or network access.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const src=readFileSync(new URL('../Hotspot.swift',import.meta.url),'utf8');
const js=src.split('static let script = #"""')[1].split('"""#')[0];
const execute=new Function('action','mode','expected','location','document','Node','getComputedStyle',js);
const location={origin:'http://192.168.0.1',pathname:'/index.html',hash:'#wifi_main_ssid'};
let applied=0, edited=0, dialog=false;
const el=(text,order,fn)=>({innerText:text,order,getClientRects:()=>[1],getAttribute:()=>null,
    compareDocumentPosition(o){return o.order>order?4:2},click:fn});
const labels=['2.4GHz Wi-Fi','5GHz Wi-Fi','关闭'];
const radios=labels.map((l,i)=>({...el('',i,()=>radios.forEach((r,j)=>r.checked=i===j)),name:'mode',labels:[el(l,i)],checked:i===2}));
const buttons=[el('应用',3,()=>applied++),el('应用',6,()=>edited++)];
const fields=[el('other',5)];
const doc={querySelectorAll(q){
    if(q.startsWith('button'))return buttons;
    if(q.startsWith('[role=dialog]'))return dialog?[el('确认',9)]:[];
    if(q==='input[type=radio]')return radios;
    if(q.startsWith('input:not'))return fields;
    throw Error(q);
}};
const cmd=(action,mode,expected)=>execute(action,mode,expected,location,doc,{DOCUMENT_POSITION_FOLLOWING:4},()=>({visibility:'visible'}));
let prev='off';
for(const mode of ['band24','band5','off']){
    assert.equal(cmd('read'),prev);
    assert.equal(cmd('select',mode,mode),'stale');
    assert.equal(cmd('select',mode,prev),'selected');
    assert.equal(cmd('read'),mode);
    assert.equal(cmd('apply',prev),'stale');
    assert.equal(cmd('apply',mode),'applied');
    prev=mode;
}
dialog=true;assert.equal(cmd('apply','off'),'dialog');dialog=false;
buttons.shift();assert.equal(cmd('apply','off'),'ambiguous');
location.origin='http://192.168.50.1';assert.equal(cmd('apply','off'),'foreign');
location.origin='http://192.168.0.1';location.hash='#login';assert.equal(cmd('apply','off'),'login');
location.hash='#wifi_main_ssid';radios[1].checked=true;assert.equal(cmd('apply','off'),'wait');
assert.equal(applied,3);assert.equal(edited,0);
console.log('PASS: 3 modes, stale state, login, wrong host, dialog, ambiguous forms, no SSID edits');
