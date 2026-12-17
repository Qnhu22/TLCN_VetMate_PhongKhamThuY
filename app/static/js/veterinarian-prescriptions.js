(() => {
  'use strict';
  const rows = document.getElementById('prescription-rows');
  const add = document.getElementById('add-prescription-row');
  if (!rows || !add) return;
  const info = JSON.parse(document.getElementById('rx-medicine-info')?.textContent || '{}');
  const fields = {activeIngredient:'Hoạt chất',strength:'Hàm lượng',dosageForm:'Dạng bào chế',indications:'Chỉ định',contraindications:'Chống chỉ định',sideEffects:'Tác dụng phụ',drugInteractions:'Tương tác',precautions:'Lưu ý',dosageInstructions:'Hướng dẫn liều tham khảo',administrationRoute:'Đường dùng tham khảo',referenceSource:'Nguồn tham khảo'};
  function refresh(row) {
    const id = row.querySelector('select').value, box = row.querySelector('[data-rx-info]'), data = info[id];
    row.querySelector('[data-rx-unit]').textContent=data?.unit ? `(${data.unit})` : 'theo đơn vị thuốc';
    const wasOpen = box.querySelector("details")?.open; box.replaceChildren(); box.hidden = !data; if (!data) return;
    function line(parent, label, value) { const p = document.createElement('p'); p.textContent = label + ': ' + value; parent.append(p); }
    const metrics=document.createElement('div'); metrics.className='rx-metrics';
    for(const [label,key] of [['Tồn hợp lệ','on_hand'],['Đang giữ','reserved'],['Khả dụng','available']]) {const cell=document.createElement('div'), strong=document.createElement('strong');cell.textContent=label;strong.textContent=data[key]==null?'Chưa xác định':Number(data[key]).toLocaleString('vi-VN',{useGrouping:false,maximumFractionDigits:3})+' '+(data.unit||'');cell.append(strong);metrics.append(cell);} box.append(metrics);
    if (/demo|mô phỏng/i.test(row.querySelector('select').selectedOptions[0]?.textContent||'')) {line(box,'Cảnh báo','Dữ liệu mô phỏng – Không sử dụng điều trị thực tế.');box.lastChild.className='vet-urgent';}
    const total = Array.from(rows.querySelectorAll('.rx-row')).filter(r=>r.querySelector('select').value===id).reduce((n,r)=>n+(Number(r.querySelector('[name=rx_quantity]').value)||0),0);
    if (data.available !== null && (Number(data.available) <= 0 || total > Number(data.available))) line(box,'Lưu ý','Tồn hiện tại không đủ; cần phối hợp kho khi cấp thuốc.');
    line(box,'Loài phù hợp',data.species.length ? data.species.join(', ') : 'Chưa khai báo');
    if (data.species_match === false) line(box,'Lưu ý','Loài của thú cưng chưa có trong danh sách khai báo; bác sĩ cần kiểm tra chuyên môn.');
    const details=document.createElement('details'), summary=document.createElement('summary'); summary.textContent='Thông tin chuyên môn tham khảo'; details.append(summary);
    for (const [key,label] of Object.entries(fields)) if(data[key]) line(details,label,data[key]);
    details.open=!!wasOpen; box.append(details);
  }
  function refreshAll(){ rows.querySelectorAll('.rx-row').forEach(refresh); }
  rows.addEventListener('change', e=>{if(e.target.matches('select,[name=rx_quantity]')) refreshAll();});
  rows.addEventListener('input', e=>{if(e.target.matches('[name=rx_quantity]')) refreshAll();});
  function renumber() {
    rows.querySelectorAll('.rx-row').forEach((row, i) => {
      row.querySelector('legend').textContent = `Thuốc ${i + 1}`;
      row.querySelector('[data-remove-rx]').disabled = rows.children.length <= 1;
    });
    add.disabled = rows.children.length >= 30;
    refreshAll();
  }
  add.addEventListener('click', () => {
    if (rows.children.length >= 30) return;
    const row = rows.firstElementChild.cloneNode(true);
    row.querySelectorAll('input, textarea, select').forEach(input => { input.value = ''; input.removeAttribute('aria-invalid'); });
    row.querySelectorAll('.rx-error').forEach(n=>n.remove());
    rows.appendChild(row);
    renumber();
    row.querySelector('select').focus();
  });
  rows.addEventListener('click', event => {
    const button = event.target.closest('[data-remove-rx]');
    if (button && rows.children.length > 1) { button.closest('.rx-row').remove(); renumber(); }
  });
  const search=document.getElementById('rx-search'), status=document.getElementById('rx-search-status');
  let sequence=0;
  search?.addEventListener('submit',async e=>{e.preventDefault();const seq=++sequence;status.textContent='Đang tìm…';try{const url=new URL(search.dataset.url,location.href);url.searchParams.set('q',search.elements.q.value);const res=await fetch(url,{headers:{Accept:'application/json'}});if(!res.ok)throw Error();const payload=await res.json();if(seq!==sequence)return;for(const item of payload.items)info[item.id]=item;for(const select of rows.querySelectorAll('select')){const chosen=select.selectedOptions[0]?.cloneNode(true), value=select.value;select.replaceChildren(new Option('Chọn thuốc',''));for(const item of payload.items)select.add(new Option(item.label,item.id));if(value&&!Array.from(select.options).some(o=>o.value===value))select.add(chosen);select.value=value;}status.textContent=payload.items.length+' thuốc phù hợp (tối đa 100).';refreshAll();}catch{if(seq===sequence)status.textContent='Không tìm được thuốc. Dữ liệu đang nhập vẫn được giữ.';}});
  const form=document.getElementById('prescription-form');
  function validate(el){if(!el.willValidate)return true;const label=el.closest('label');if(!label)return el.validity.valid;label.querySelector('.rx-error')?.remove();const ok=el.validity.valid && (!el.required||el.value.trim()!=='');el.setAttribute('aria-invalid',String(!ok));if(!ok){const note=document.createElement('span');note.className='rx-error';note.textContent=el.validity.valueMissing||!el.value.trim()?'Vui lòng nhập hoặc chọn thông tin.':'Giá trị không hợp lệ; kiểm tra giới hạn và định dạng.';label.append(note);}return ok;}
  form.addEventListener('focusout',e=>{if(e.target.matches('input,select,textarea'))validate(e.target);});
  form.addEventListener('input',e=>{if(e.target.matches('[aria-invalid=true]'))validate(e.target);});
  form.addEventListener('invalid',e=>validate(e.target),true);
  form.addEventListener('submit',e=>{const invalid=Array.from(form.elements).filter(el=>!validate(el));if(invalid.length){e.preventDefault();invalid[0].focus();}});
  renumber();
})();
