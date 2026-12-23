// Offline representation of the vendor form. No page load, device access or actual login.
import {readFileSync} from "node:fs";
import assert from "node:assert/strict";
const src = readFileSync(new URL("../ManagementLogin.swift",import.meta.url),"utf8");
const code = src.split('static let script = #"""')[1].split('"""#')[0];
const run = new Function("location","document","getComputedStyle","HTMLInputElement","password",code);
const location={origin:"http://192.168.0.1",pathname:"/index.html",hash:"#login"};
class Input {
    maxLength=32;
    focus(){}
    blur(){if(this.changeOnBlur)this.value="modified"}
    get value(){return this.v??""}
    set value(v){this.v=v}
    dispatchEvent(e){events.push(e.type)}
    getClientRects(){return [1]}
}
const field = new Input(), fields=[field], events=[];
field.form={id:"frmLogin"};field.id="txtPwd";
let count=0;
const button = {form:field.form,id:"btnLogin",innerText:"登 录", getAttribute:()=>null, getClientRects:()=>[1], click(){count++}};
const buttons=[button], dialogs=[];
const doc = {title:"RedCap Mobile Hotspot",querySelectorAll(q){
    if(q==="input[type=password]") return fields;
    if(q.startsWith("button,")) return buttons;
    if(q.startsWith("#confirm,")) return dialogs;
    throw Error(q);
}};
const call = p=>run(location,doc,()=>({visibility:"visible"}),Input,p);
const fixture = "offline fixture";
assert.equal(call(null),"ready");
assert.equal(field.value,"");
location.origin="http://192.168.0.11"; assert.equal(call(fixture),"foreign");
location.origin="http://192.168.0.1"; location.hash="#home"; assert.equal(call(fixture),"foreign");
location.hash="#login";doc.title="Other router"; assert.equal(call(fixture),"foreign");
doc.title="RedCap";fields.push(new Input()); assert.equal(call(fixture),"wait");fields.pop();
buttons.push(button);assert.equal(call(fixture),"wait");buttons.pop();
const warning={getClientRects:()=>[1],closest:()=>null,matches:()=>true,innerText:""};
dialogs.push(warning);assert.equal(call(fixture),"notice");
warning.matches=()=>false;
assert.equal(call(null),"ready");
warning.innerText="密码错误";
assert.equal(call(null),"notice");assert.equal(call(fixture),"notice");
warning.innerText="登录已锁定";
assert.equal(call(fixture),"notice");assert.equal(count,0);dialogs.pop();
button.id="btnOther";assert.equal(call(fixture),"wait");button.id="btnLogin";
field.value="already typed";assert.equal(call(fixture),"occupied");assert.equal(field.value,"already typed");
field.value="";button.disabled=true;assert.equal(call(fixture),"disabled");assert.equal(field.value,"");
assert.equal(count,0);button.disabled=false;events.length=0;
assert.equal(call(fixture),"submitted");assert.equal(count,1);assert.equal(field.value,fixture);
assert.deepEqual(events,["input","change"]);assert.equal(call(fixture),"occupied");assert.equal(count,1);
console.log("PASS non-submitting form check, wrong page, multiple fields, manual text, disabled and single submission");

field.value="";
assert.equal(call("x".repeat(33)),"length");
assert.equal(call("has\nnewline"),"length");
field.changeOnBlur=true;
assert.equal(call(fixture),"changed");
assert.equal(count,1);
assert.equal(field.value,"");
field.changeOnBlur=false;
field.form={};
assert.equal(call(fixture),"wait");
assert.equal(count,1);

const feedbackCode=src.split('static let feedback = #"""')[1].split('"""#')[0];
const read=new Function("location","document","getComputedStyle",feedbackCode);
const message={innerText:"", getClientRects:()=>[1],closest:()=>null};
const modal={querySelectorAll:()=>[message],querySelector:()=>field};
const inspect=()=>read(location,modal,()=>({visibility:"visible"}));
message.innerText="密码不正确，您还有 2 次机会";
assert.equal(inspect(),"rejected");
message.innerText="密码错误，再试 2 次后将被锁定";
assert.equal(inspect(),"rejected");
message.innerText="密码错误，账号已锁定";
assert.equal(inspect(),"locked");
message.innerText="";
assert.equal(inspect(),"returned");
field.value="fixture";
message.innerText="正在登录";
message.closest=()=>({});
assert.equal(inspect(),"waiting");
message.closest=()=>null;
assert.equal(inspect(),"notice");
location.hash="#home";
assert.equal(inspect(),"waiting");
assert.equal(count,1);
console.log("PASS length, changed field, mixed forms, rejected/locked messages, loading and no extra clicks");
