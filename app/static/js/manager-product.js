(()=>{const file=document.getElementById('mpFile'),img=document.getElementById('mpPreview'),empty=document.getElementById('mpEmpty'),remove=document.getElementById('mpRemove'),err=document.getElementById('mpImageError');if(!file)return;let preview;const original=img.getAttribute('src');function show(src){img.hidden=!src;empty.hidden=!!src;if(src)img.src=src;else img.removeAttribute('src');}file.addEventListener('change',()=>{if(preview)URL.revokeObjectURL(preview);const f=file.files[0];err.textContent='';if(!f){show(remove.value==='1'?null:original);return;}if(!['image/jpeg','image/png','image/webp'].includes(f.type)||f.size>5*1024*1024){file.value='';err.textContent='Chọn ảnh JPG, PNG hoặc WebP tối đa 5 MB.';show(remove.value==='1'?null:original);return;}remove.value='0';preview=URL.createObjectURL(f);show(preview);});document.getElementById('mpClear').addEventListener('click',()=>{file.value='';remove.value='1';if(preview)URL.revokeObjectURL(preview);show(null);err.textContent='Ảnh sẽ được bỏ khi lưu sản phẩm.';});})();

(()=>{const root=document.getElementById('mpVariantOptions');if(!root)return;function sync(){const mode=root.querySelector('input:checked').value;document.querySelectorAll('[data-variant]').forEach(el=>{const k=el.dataset.variant;const active=k===mode||(k==='label'&&mode!=='none');el.hidden=!active;el.querySelectorAll('input,select').forEach(x=>{x.disabled=!active;x.required=active;});});}root.addEventListener('change',sync);sync();})();

(()=>{const med=document.getElementById('inventoryIsMedicine'),rx=document.querySelector('[name=requiresPrescription]'),policy=document.getElementById('mpSalePolicy'),ship=document.querySelector('[name=isShippable]'),help=document.getElementById('mpPolicyHelp');if(!med||!rx||!policy||!ship)return;function sync(){const allowed=med.checked?(rx.checked?['NOT_AVAILABLE','PRESCRIPTION_REQUIRED']:['NOT_AVAILABLE','CONSULTATION_REQUIRED','PRESCRIPTION_REQUIRED']):Array.from(policy.options,o=>o.value);for(const o of policy.options)o.disabled=!allowed.includes(o.value);if(!allowed.includes(policy.value))policy.value=med.checked&&rx.checked?'PRESCRIPTION_REQUIRED':'NOT_AVAILABLE';const blocked=med.checked||policy.value!=='DIRECT';if(blocked)ship.checked=false;ship.disabled=blocked;help.textContent=med.checked?'Thuốc không bán trực tiếp online. Chọn tư vấn hoặc yêu cầu đơn phù hợp.':blocked?'Chỉ sản phẩm bán trực tiếp mới hỗ trợ giao tận nơi.':'';}[med,rx,policy].forEach(x=>x.addEventListener('change',sync));sync();})();

(()=>{
    const type=document.getElementById('inventoryProductType');
    const medical=document.getElementById('inventoryIsMedicine');
    const vaccineFields=document.getElementById('inventoryVaccineFields');
    const select=document.getElementById('inventoryExistingVaccine');
    if(!type||!medical||!vaccineFields)return;
    const choices=JSON.parse(document.getElementById('inventoryVaccineChoices')?.textContent||'{}');
    const form=type.form;
    function sync(){
        medical.checked=type.value!=='OTHER';
        medical.dispatchEvent(new Event('change'));
        vaccineFields.hidden=type.value!=='VACCINE';
        vaccineFields.disabled=type.value!=='VACCINE';
        form.querySelectorAll('[data-vaccine-shipping], [data-vaccine-shop]').forEach(section=>{
            section.hidden=type.value==='VACCINE';
        });
    }
    function choose(){
        const selected=choices[select?.value];
        const token=document.getElementById('inventoryVaccineRevision');
        if(token)token.value=selected?.revision||'';
        if(!selected)return;
        const values={name:selected.name,manufacturer:selected.manufacturer||'',targetDisease:selected.targetDisease,
            primaryDoseCount:selected.primaryDoseCount,primaryIntervals:selected.primaryIntervals.join(', '),
            boosterIntervalDays:selected.boosterIntervalDays||'',status:selected.isActive?'ACTIVE':'INACTIVE'};
        for(const [key,value] of Object.entries(values)){
            const input=form.elements.namedItem(key);
            if(input)input.value=value;
        }
        for(const input of form.querySelectorAll('[name=speciesIDs]'))input.checked=String(input.value)===String(selected.speciesID);
    }
    type.addEventListener('change',sync);
    select?.addEventListener('change',choose);
    sync();
})();
