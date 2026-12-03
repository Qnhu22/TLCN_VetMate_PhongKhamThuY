document.addEventListener('DOMContentLoaded', () => {
 const f=document.getElementById('vmr-proposal-form'); if(!f)return;
 const day=f.elements.day, vet=f.elements.vet_id, slot=f.elements.slot, msg=document.getElementById('proposal-message'), submit=f.querySelector('[type=submit]');
 let options=[], seq=0, inSession=false, duration=0;
 for(const el of [day,vet,slot]) Object.assign(el.style,{width:'100%',boxSizing:'border-box',padding:'10px',borderRadius:'10px',background:'var(--rm-surface)',color:'inherit',border:'1px solid var(--rm-border)'});
 function reset(el,label){el.replaceChildren(new Option(label,''));el.disabled=true;}
 function update(){const v=options.find(x=>x.id===vet.value);submit.disabled=!(v&&v.sendable.includes(slot.value));msg.textContent=!inSession?'Đã ngoài giờ làm việc. Bạn vẫn có thể tra cứu nhưng chưa thể gửi đề xuất.':!options.length?'Không còn khung giờ phù hợp.':slot.value&&submit.disabled?'Khung giờ này không đủ 10 phút phản hồi trước thời hạn.':!options.some(x=>x.sendable.length)?'Không đủ thời gian phản hồi để gửi đề xuất.':`Thời lượng dịch vụ: ${v?.duration ?? duration} phút.`;}
 function slots(){reset(slot,'Chọn giờ khám');submit.disabled=true;const v=options.find(x=>x.id===vet.value);if(v){for(const t of v.slots)slot.add(new Option(t,t));slot.disabled=false;}update();}
 async function load(){const n=++seq;options=[];reset(vet,'Chọn bác sĩ');reset(slot,'Chọn giờ khám');submit.disabled=true;if(!day.value||!day.checkValidity())return;msg.textContent='Đang tải khung giờ…';try{const u=new URL(f.dataset.options,location.origin);u.searchParams.set('day',day.value);u.searchParams.set('version',f.elements.appointment_version.value);const r=await fetch(u,{cache:'no-store'});const d=await r.json();if(n!==seq)return;if(!r.ok)throw Error(d.error||'Không tải được khung giờ.');options=d.vets;inSession=d.in_session;duration=d.duration;for(const v of options)vet.add(new Option(v.name,v.id));vet.disabled=!options.length;update();}catch(e){if(n===seq)msg.textContent=e.message;}}
 day.addEventListener('change',load);vet.addEventListener('change',slots);slot.addEventListener('change',update);f.addEventListener('submit',e=>{const v=options.find(x=>x.id===vet.value);if(!v||!v.sendable.includes(slot.value)){e.preventDefault();update();}},true);
 const trigger=document.querySelector('[data-vmr-open="vmr-proposal"]');
 if(trigger)trigger.addEventListener('click',load);
 const counter=document.getElementById('vmr-counter-choice');
 if(counter)counter.addEventListener('toggle',()=>{if(counter.open)load();});
});
