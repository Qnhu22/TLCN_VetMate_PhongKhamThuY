(()=>{'use strict';
const active=new Map();
function position(){const header=document.querySelector(".public-sticky-header");document.documentElement.style.setProperty("--vm-toast-top",Math.max(12,header?header.getBoundingClientRect().bottom+12:12)+"px");}
window.addEventListener("resize",position);window.addEventListener("scroll",position,{passive:true});position();
const titles={success:'Thành công',warning:'Lưu ý',error:'Không thể thực hiện',info:'Thông tin'};
function show(message,type='info',action=null){
 if(!message)return; if(!Object.hasOwn(titles,type))type='info';
 const key=type+':'+message+':'+(action?.href||'');if(active.has(key)){active.get(key).restart();return;}
 let host=document.getElementById('vm-toast-host');if(!host){host=document.createElement('div');host.id='vm-toast-host';document.body.append(host);}
 const node=document.createElement('div');node.className='vm-toast vm-toast-'+type;node.setAttribute('role',type==='error'||type==='warning'?'alert':'status');
 const body=document.createElement('div'),title=document.createElement('strong'),msg=document.createElement('div'),close=document.createElement('button'),bar=document.createElement('div');
 title.textContent=titles[type];msg.textContent=message;body.append(title,msg);if(action?.href&&action?.label){const link=document.createElement("a");link.className="vm-toast-action";link.href=action.href;link.textContent=action.label;body.append(link);}close.type='button';close.textContent='×';close.setAttribute('aria-label','Đóng thông báo');bar.className='vm-toast-progress';node.append(body,close,bar);host.append(node);
 const duration=type==='warning'||type==='error'?7000:5000;let remaining=duration,start=0,timer,animation;
 function stop(){clearTimeout(timer);if(animation)animation.pause();}
 function remove(){stop();active.delete(key);node.remove();}
 function resume(){start=performance.now();timer=setTimeout(remove,remaining);if(animation)animation.play();}
 function pause(){if(!timer)return;remaining=Math.max(0,remaining-(performance.now()-start));stop();timer=null;}
 function restart(){stop();remaining=duration;if(animation)animation.cancel();animation=bar.animate([{transform:'scaleX(1)'},{transform:'scaleX(0)'}],{duration,fill:'forwards'});resume();if(node.matches(':hover')||node.contains(document.activeElement))pause();}
 close.onclick=remove;node.addEventListener('mouseenter',pause);node.addEventListener('mouseleave',()=>{if(!timer&&!node.contains(document.activeElement))resume()});node.addEventListener('focusin',pause);node.addEventListener('focusout',e=>{if(!node.contains(e.relatedTarget)&&!node.matches(':hover')&&!timer)resume()});
 active.set(key,{restart,remove});if(active.size>4)active.values().next().value.remove();restart();
}
window.VetMateToast={show};
})();
