(() => {const scope=document.querySelector('#vmv-scope');if(!scope)return;const update=()=>document.querySelectorAll('[data-scope]').forEach(el=>{el.hidden=el.dataset.scope!==scope.value;el.disabled=el.hidden;});scope.addEventListener('change',update);update();})();

(() => {
 const form=document.querySelector('.vmv-form'); if(!form)return;
 const key=form.dataset.draftKey, status=document.querySelector('#vmv-draft-status');
 const fields=Array.from(form.querySelectorAll('input,select,textarea')).filter(e=>e.name!=='csrf_token');
 const syncDates=()=>form.querySelectorAll('[data-date-part]').forEach(d=>{const t=form.querySelector('[data-time-part="'+d.dataset.datePart+'"]');form.elements.namedItem(d.dataset.datePart).value=d.value&&t.value?d.value+'T'+t.value:'';});
 const save=()=>{syncDates();try{sessionStorage.setItem(key,JSON.stringify(fields.map(e=>({name:e.name,value:e.value,checked:e.checked,type:e.type,date:e.dataset.datePart,time:e.dataset.timePart}))));status.textContent='Đã lưu bản nháp trong tab này.';}catch(e){status.textContent='Không thể lưu bản nháp trên trình duyệt này.';}};
 if(form.dataset.posted!=='1'){try{const draft=JSON.parse(sessionStorage.getItem(key)||'null');if(Array.isArray(draft)){fields.forEach(e=>{const r=draft.find(r=>e.dataset.datePart?r.date===e.dataset.datePart:e.dataset.timePart?r.time===e.dataset.timePart:r.name===e.name&&(e.type!=='checkbox'||r.value===e.value));if(r){if(e.type==='checkbox')e.checked=r.checked;else e.value=r.value;}});status.textContent='Đã khôi phục bản nháp.';}}catch(e){}}
 syncDates();form.querySelector('#vmv-scope').dispatchEvent(new Event('change'));
 form.addEventListener('input',save);form.addEventListener('change',save);form.addEventListener('submit',save);
 form.querySelector('[data-draft-cancel]').addEventListener('click',()=>{try{sessionStorage.removeItem(key);}catch(e){}});
 if(form.dataset.posted==='1')save();
 const f=n=>form.elements.namedItem(n), kind=f('kind'), value=f('value'), code=f('code');
 const fmt=new Intl.NumberFormat('vi-VN',{maximumFractionDigits:2});
 const config=JSON.parse(document.querySelector('#vmv-existing').textContent);
 const taken=new Set(config.codes.map(x=>x.toUpperCase())); if(config.original)taken.delete(config.original.toUpperCase());
 const help=document.querySelector('#vmv-code-help');
 function check(){const duplicate=taken.has(code.value.trim().toUpperCase());code.setCustomValidity(duplicate?'Mã voucher đã tồn tại.':'');help.textContent=duplicate?'Mã đã tồn tại, hãy chọn mã khác.':'Tự nhập hoặc gợi ý mã theo ưu đãi.';}
 function update(){const percent=kind.value.endsWith('PERCENT');value.min=percent?'0.01':'1';value.step=percent?'0.01':'1';if(percent)value.max='100';else value.removeAttribute('max');document.querySelector('#vmv-value-label').textContent=`Giá trị giảm (${percent?'%':'đ'})`;document.querySelector('#vmv-value-preview').textContent=value.value?fmt.format(Number(value.value))+(percent?'%':' đ'):'';}
 document.querySelector('#vmv-suggest').addEventListener('click',()=>{if(!value.value||!value.checkValidity()){value.dispatchEvent(new Event('input',{bubbles:true}));value.focus();return;}const date=new Intl.DateTimeFormat('en-GB',{timeZone:'Asia/Ho_Chi_Minh',month:'2-digit',year:'2-digit'}).formatToParts(new Date());const part=t=>date.find(x=>x.type===t).value;const n=Number(value.value);const suffix=kind.value.endsWith('PERCENT')?String(n).replace('.','P'):n%1000===0?n/1000+'K':String(n);const base=(kind.value.startsWith('SHIPPING')?'SHIP':'PET')+suffix+part('month')+part('year');let candidate=base,i=2;while(taken.has(candidate)||candidate===code.value.toUpperCase())candidate=base+'-'+i++;code.value=candidate;check();save();});
 code.addEventListener('input',()=>{code.value=code.value.toUpperCase();check();});kind.addEventListener('change',update);value.addEventListener('input',update);update();check();
 function release(){f('reason').required=f('isActive').checked!==(form.dataset.originalActive==='1');document.querySelector('#vmv-release').textContent=!f('isActive').checked?'Chưa kích hoạt — lưu cấu hình, chưa cho phép sử dụng.':f('isPublic').checked?'Đã chọn kích hoạt và công khai — còn phụ thuộc thời gian và điều kiện.':'Đã chọn kích hoạt — không hiển thị công khai.';}
 ['isActive','isPublic'].forEach(n=>f(n).addEventListener('change',release));release();

 ['maxDiscount','minSubtotal'].forEach(n=>{const el=f(n),preview=document.createElement('small');preview.className='vmv-help';el.after(preview);const show=()=>preview.textContent=el.value?fmt.format(Number(el.value))+' đ':'';el.addEventListener('input',show);show();});
})();

(() => {
 const form=document.querySelector('.vmv-form'); if(!form)return;
 const f=n=>form.elements.namedItem(n), summary=document.querySelector('#vmv-errors');
 const fields=[...form.querySelectorAll('input:not([type=hidden]):not([type=checkbox]),select,textarea')];
 const touched=new Set(); let submitted=false;
 const labels={value:'Giá trị giảm',maxDiscount:'Giảm tối đa',minSubtotal:'Giá trị hàng tối thiểu',usageLimit:'Tổng lượt',perOwnerLimit:'Lượt mỗi chủ nuôi',code:'Mã voucher',name:'Tên voucher',reason:'Lý do thay đổi trạng thái'};
 const errors=new Map();
 const config=JSON.parse(document.querySelector('#vmv-existing').textContent);
 const taken=new Set(config.codes.map(x=>x.toUpperCase())); if(config.original)taken.delete(config.original.toUpperCase());
 function validate(){
  errors.clear(); const add=(el,msg)=>{if(el&&!errors.has(el))errors.set(el,msg);};
  for(const el of fields){if(el.disabled)continue; const n=el.name, label=labels[n]||el.getAttribute('aria-label')||'Thông tin này';
   if(el.validity.badInput)add(el,`${label}: vui lòng nhập số hợp lệ.`);
   else if(el.required&&!el.value.trim())add(el,`${label}: vui lòng nhập thông tin.`);
   else if(el.dataset.timePart&&!/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(el.value))add(el,'Nhập giờ theo định dạng HH:mm (00:00–23:59).');
   else if(el.validity.rangeUnderflow)add(el,n==='minSubtotal'?'Giá trị hàng tối thiểu không được âm.':`${label} phải lớn hơn 0.`);
   else if(el.validity.rangeOverflow)add(el,n==='value'?'Giá trị giảm không được vượt quá 100%.':`${label} vượt giới hạn.`);
   else if(el.validity.stepMismatch)add(el,n==='value'&&f('kind').value.endsWith('PERCENT')?'Chỉ nhập tối đa 2 chữ số thập phân.':`${label} phải là số nguyên.`);
   else if(el.validity.patternMismatch)add(el,n==='code'?'Mã chỉ gồm chữ cái, số, dấu gạch ngang và gạch dưới.':`${label} không đúng định dạng.`);
   else if(el.validity.tooLong)add(el,`${label} vượt độ dài cho phép.`);
  }
  if(taken.has(f('code').value.trim().toUpperCase()))add(f('code'),'Mã voucher đã tồn tại. Vui lòng chọn mã khác.');
  if(Number(f('perOwnerLimit').value)>Number(f('usageLimit').value))add(f('perOwnerLimit'),'Lượt mỗi chủ nuôi không được vượt tổng lượt.');
  const date=n=>f(n).value, dateEl=n=>form.querySelector(`[data-date-part="${n}"]`);
  for(const [a,b] of [['collectFrom','collectUntil'],['validFrom','validUntil']])if(date(a)&&date(b)&&date(a)>=date(b))add(dateEl(b),'Thời gian kết thúc phải sau thời gian bắt đầu.');
  if(date('collectUntil')&&date('validUntil')&&date('collectUntil')>date('validUntil'))add(dateEl('collectUntil'),'Kết thúc thu thập không được sau kết thúc sử dụng.');
  if(f('fulfillment').value==='PICKUP'&&(f('kind').value.startsWith('SHIPPING')||f('payment').value!=='ALL'))add(f('fulfillment'),'Nhận tại phòng khám không tương thích với ưu đãi phí ship hoặc điều kiện thanh toán đã chọn.');
  const scope=f('scope').value;if(scope!=='ALL'&&!form.querySelector(`[name="${scope}"]:checked`))add(f('scope'),'Vui lòng chọn ít nhất một sản phẩm hoặc danh mục.');
  for(const el of fields){let msg=errors.get(el);const show=msg&&(submitted||touched.has(el));let note=document.getElementById(el.dataset.vmvError||'');if(!note){note=document.createElement('small');note.id='vmv-error-'+fields.indexOf(el);note.className='vmv-field-error';note.hidden=true;el.dataset.vmvError=note.id;(el.closest('.vmv-date-row')||el.closest('.vmv-code-row')||el).after(note);el.setAttribute('aria-describedby',[el.getAttribute('aria-describedby'),note.id].filter(Boolean).join(' '));}note.hidden=!show;note.textContent=show?msg:'';el.classList.toggle('vmv-invalid',!!show);if(show)el.setAttribute('aria-invalid','true');else el.removeAttribute('aria-invalid');}
  summary.hidden=!submitted||!errors.size;summary.replaceChildren();if(!summary.hidden){const h=document.createElement('strong');h.textContent=`Không thể lưu voucher — ${errors.size} trường chưa hợp lệ.`;summary.append(h);const ul=document.createElement('ul');for(const msg of errors.values()){const li=document.createElement('li');li.textContent=msg;ul.append(li);}summary.append(ul);}
  return errors.size===0;
 }
 form.noValidate=true;
 for(const event of ['input','change','focusout'])form.addEventListener(event,e=>{if(fields.includes(e.target))touched.add(e.target);validate();});
 form.addEventListener('submit',e=>{submitted=true;if(!validate()){e.preventDefault();const first=errors.keys().next().value;first.focus({preventScroll:true});first.scrollIntoView({block:'center'});}});
 validate();
})();
