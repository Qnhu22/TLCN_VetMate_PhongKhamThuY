(()=>{document.querySelectorAll('[data-refund-copy]').forEach(b=>b.addEventListener('click',async()=>{try{await navigator.clipboard.writeText(b.dataset.refundCopy);b.textContent='Đã sao chép'}catch{b.textContent='Sao chép không thành công'}}));const b=document.querySelector('[data-refund-lookup]');if(!b)return;const f=b.closest('form'),{bank,account,holder}=f.elements,msg=f.querySelector('[data-lookup-status]');let revision=0;[bank,account].forEach(el=>{el.addEventListener('input',()=>{revision++;holder.value='';msg.textContent='Tra cứu lại hoặc nhập tên thủ công.'});el.addEventListener('change',()=>{if(el===bank){revision++;holder.value='';msg.textContent='Tra cứu lại hoặc nhập tên thủ công.'}})});b.addEventListener('click',async()=>{if(!bank.value||!/^\d{6,24}$/.test(account.value)){msg.textContent='Chọn ngân hàng và nhập số tài khoản hợp lệ.';return}const v=++revision;b.disabled=true;msg.textContent='Đang tra cứu…';try{const r=await fetch(b.dataset.url,{method:'POST',headers:{'Content-Type':'application/json','X-CSRF-Token':f.dataset.csrf},body:JSON.stringify({bank:bank.value,account:account.value})});const j=await r.json();if(v!==revision)return;if(!r.ok)throw Error(j.error);holder.value=j.holder;msg.textContent='Đã tra cứu tên. Kiểm tra lại trước khi gửi.'}catch(e){if(v===revision)msg.textContent=e.message||'Không tra cứu được. Nhập tên thủ công.'}finally{b.disabled=false}})})();

(()=>{
 let panel=document.querySelector('[data-refund-status-url]');
 if(!panel || panel.dataset.refundState!=='NEED_REFUND')return;
 let busy=false, timer;
 async function check(manual=false){
   if(busy || !panel || panel.dataset.refundState!=='NEED_REFUND')return;
   busy=true;
   const msg=panel.querySelector('[data-refund-poll-message]');
   try{
     const response=await fetch(panel.dataset.refundStatusUrl,{cache:'no-store',credentials:'same-origin',headers:{Accept:'application/json'},signal:AbortSignal.timeout(10000)});
     if(!response.ok)throw Error('status');
     const data=await response.json();
     if(String(Number(data.ready))!==panel.dataset.refundReady || String(Number(data.checked))!==panel.dataset.refundChecked || String(Number(data.has_account))!==panel.dataset.refundAccount || data.status!==panel.dataset.refundState || String(Number(data.observed))!==panel.dataset.refundObserved || data.reference!==panel.dataset.refundReference){
       const template=document.createElement('template'); template.innerHTML=data.html.trim();
       const next=template.content.firstElementChild;
       if(!next){panel.remove();panel=null;clearInterval(timer);return;}
       panel.replaceWith(next);panel=next;
       if(panel.dataset.refundState!=='NEED_REFUND')clearInterval(timer);
     }else if(msg){msg.textContent=manual?'Chưa có cập nhật giao dịch mới.':'';}
   }catch(e){if(msg)msg.textContent='Chưa kiểm tra được giao dịch. Hệ thống sẽ thử lại; không chuyển thêm nếu đã chuyển tiền.';}
   finally{busy=false;}
 }
 document.addEventListener('click',e=>{if(e.target.closest('[data-refund-refresh]'))check(true);});
 document.addEventListener('visibilitychange',()=>{if(!document.hidden)check();});
 timer=setInterval(()=>{if(!document.hidden)check();},3000);check();
})();
