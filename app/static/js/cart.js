(()=>{'use strict';
const widget=document.getElementById('vm-cart-widget'); if(!widget)return;
const key='vetmate-guest-cart-v1', owner=widget.dataset.owner==='1', mini=document.getElementById('vm-cart-mini'), toggle=document.getElementById('vm-cart-toggle');
let chain=Promise.resolve(), latest=null;
const selectionKey='vetmate-checkout-selection-v1';
let selected;
try { const raw=JSON.parse(sessionStorage.getItem(selectionKey)); selected=Array.isArray(raw)?new Set(raw.filter(x=>typeof x==='string')):null; } catch { selected=null; }
function persist(){try{sessionStorage.setItem(selectionKey,JSON.stringify([...selected]))}catch{}}
document.addEventListener("vm-delivery-change",()=>selectedSummary());
function selectedSummary(){
 if(!latest)return;
 const eligible=latest.items.filter(x=>!x.issue), chosen=eligible.filter(x=>selected.has(x.id));
 const cents=chosen.reduce((a,x)=>a+BigInt(x.subtotal_minor),0n);
 const delivery=document.querySelector('[data-cart-delivery] [name=method]:checked');
 if(delivery){const grand=cents;document.querySelector('[data-cart-delivery] [data-grand]').textContent=delivery.value==='DELIVERY'&&chosen.length?'Chưa gồm phí giao hàng':new Intl.NumberFormat('vi-VN').format(grand/100n)+(grand%100n?','+String(grand%100n).padStart(2,'0'):'')+' ₫';}
 const total=new Intl.NumberFormat('vi-VN').format(cents/100n)+(cents%100n?','+String(cents%100n).padStart(2,'0'):'')+' ₫';
 document.querySelectorAll('[data-cart-selected-total]').forEach(n=>n.textContent=total);
 document.querySelectorAll('[data-cart-checkout]').forEach(n=>n.hidden=!chosen.length);
 document.querySelectorAll('[data-cart-blocked]').forEach(n=>n.hidden=!!chosen.length);
 document.querySelectorAll('[data-cart-shipping]').forEach(n=>n.hidden=!chosen.some(x=>!x.shippable));
 document.querySelectorAll('[data-cart-select-all]').forEach(n=>{n.checked=!!eligible.length&&chosen.length===eligible.length;n.indeterminate=chosen.length>0&&chosen.length<eligible.length;n.disabled=!eligible.length;});
}
document.querySelectorAll('[data-cart-select-all]').forEach(n=>n.addEventListener('change',()=>{if(!latest)return;selected=new Set(n.checked?latest.items.filter(x=>!x.issue).map(x=>x.id):[]);persist();render(latest)}));
const read=()=>{try{return JSON.parse(localStorage.getItem(key))||{items:{},token:null}}catch{return {items:{},token:null}}};
const save=v=>localStorage.setItem(key,JSON.stringify(v));
const message=(t,type='success',action=null)=>{if(t)window.VetMateToast.show(t,type,action)};
const el=(tag,text,cls)=>{const n=document.createElement(tag);if(text)n.textContent=text;if(cls)n.className=cls;return n};
async function api(action,extra={}){const r=await fetch(widget.dataset.api,{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-Token':widget.dataset.csrf},body:JSON.stringify({action,...extra}),cache:'no-store'});if(!r.ok){let msg='Không thể cập nhật giỏ hàng.';try{msg=(await r.json()).error||msg}catch{}throw Error(msg)}return r.json()}
function button(text,fn){const b=el('button',text);b.type='button';b.addEventListener('click',fn);return b}
function render(data){
 latest=data;
 if(selected===null)selected=new Set(document.querySelector('[data-selected-only]')?[]:data.items.filter(x=>!x.issue).map(x=>x.id));
 selected=new Set(data.items.filter(x=>!x.issue&&selected.has(x.id)).map(x=>x.id));
 persist();
 document.querySelectorAll('[data-cart-count]').forEach(n=>n.textContent=data.count);
 document.querySelectorAll('[data-cart-total]').forEach(n=>n.textContent=data.total);
 selectedSummary();
 document.querySelectorAll('[data-cart-list]').forEach(list=>{
 const visible=list.hasAttribute('data-selected-only')?data.items.filter(x=>selected.has(x.id)):data.items;
 list.replaceChildren();if(!visible.length){list.append(el('p','Giỏ hàng đang trống. Hãy khám phá cửa hàng VetMate!','vm-cart-empty'));return}
 for(const item of visible){
 const row=el('article','','vm-cart-row'),img=el('img');img.src=item.image;img.alt='';if(list.dataset.full){const check=el('input');check.type='checkbox';check.checked=selected.has(item.id);check.disabled=!!item.issue;check.setAttribute('aria-label','Chọn '+item.name);check.addEventListener('change',()=>{if(check.checked)selected.add(item.id);else selected.delete(item.id);persist();selectedSummary()});row.append(check)}row.append(img);
 const body=el('div','','vm-cart-info'),name=el(item.url?'a':'strong',item.name,'vm-cart-name');if(item.url)name.href=item.url;
 body.append(name,el('small',item.variant||''),el('p',item.price));if(item.issue)body.append(el('p',item.issue,'vm-cart-warning'));row.append(body);
 const controls=el('div','','vm-cart-controls');
 if(list.dataset.full){const step=el('div','','vm-cart-step');const change=qty=>{row.querySelectorAll('button,input').forEach(n=>n.disabled=true);run('set',{id:item.id,quantity:qty}).finally(()=>row.querySelectorAll('button,input').forEach(n=>n.disabled=false))};
 const minus=button('−',()=>change(item.quantity-1));minus.disabled=item.quantity<=1;
 const input=el('input');input.type='number';input.min='1';input.max='999';input.step='1';input.value=item.quantity;input.setAttribute('aria-label','Số lượng '+item.name);input.addEventListener('change',()=>{if(input.reportValidity())change(Number(input.value));else input.value=item.quantity});input.addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();input.blur()}});
 const plus=button('+',()=>change(item.quantity+1));plus.disabled=!!item.issue||item.quantity>=Math.min(999,item.stock??0);step.append(minus,input,plus);controls.append(step);
 }else controls.append(el('small','SL: '+item.quantity));
 controls.append(el('strong',item.subtotal,'vm-cart-subtotal'));
 if(!list.hasAttribute('data-readonly'))controls.append(button('Xóa',()=>run('set',{id:item.id,quantity:0})));
 row.append(controls);list.append(row)
 }});
}
async function work(action,extra){let guest=read();if(owner&&Object.keys(guest.items).length){if(!guest.token){guest.token=crypto.randomUUID();save(guest)}await api('merge',{items:guest.items,token:guest.token});if(read().token===guest.token)localStorage.removeItem(key)}const result=await api(action,{...extra,...(!owner?{items:guest.items}:{})});if(!owner&&action!=='view'){save({items:Object.fromEntries(result.items.map(x=>[x.id,x.quantity])),token:null})}if(action==='add'&&selected!==null)selected.add(String(extra.id));render(result);message(action==='add'?'Đã thêm vào giỏ hàng.':action==='set'?'Đã cập nhật giỏ hàng.':'','success',action==='add'?{label:'Xem giỏ hàng',href:widget.dataset.cartUrl}:null);}
function run(action,extra={}){chain=chain.then(()=>navigator.locks?navigator.locks.request(key,()=>work(action,extra)):work(action,extra)).catch(async e=>{message(e.message,'warning');try{render(await api('view',owner?{}:{items:read().items}))}catch{}});return chain}
toggle.onclick=()=>{mini.hidden=!mini.hidden;toggle.setAttribute('aria-expanded',String(!mini.hidden));if(!mini.hidden)run('view')};widget.querySelector('[data-cart-close]').onclick=()=>{mini.hidden=true;toggle.setAttribute('aria-expanded','false');toggle.focus()};document.addEventListener('click',e=>{if(!mini.hidden&&!widget.contains(e.target)){mini.hidden=true;toggle.setAttribute('aria-expanded','false')}});document.addEventListener('keydown',e=>{if(e.key==='Escape'&&!mini.hidden)widget.querySelector('[data-cart-close]').click()});document.querySelectorAll('[data-cart-add]').forEach(form=>form.addEventListener('submit',e=>{e.preventDefault();run('add',{id:form.dataset.cartAdd,quantity:Number(form.elements.quantity.value)})}));window.addEventListener('storage',e=>{if(e.key===key)run('view')});window.addEventListener('pageshow',()=>run('view'));
})();
