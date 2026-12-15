(() => {
  const root = document.querySelector('.rs-shop');
  if (!root) return;
  const key = 'vetmate:scroll:' + location.pathname + location.search;
  const scroller = (() => { for(let e=root.parentElement;e;e=e.parentElement){if(/auto|scroll/.test(getComputedStyle(e).overflowY)&&e.scrollHeight>e.clientHeight)return e;} return document.scrollingElement; })();
  try {
    const saved = JSON.parse(sessionStorage.getItem(key) || 'null');
    sessionStorage.removeItem(key);
    if(saved && Date.now()-saved.time<60000){
      const restore=()=>{const panel=saved.panel && document.querySelector(saved.panel); if(panel && saved.top!==null) scroller.scrollTop += panel.getBoundingClientRect().top-saved.top; else scroller.scrollTop=saved.y;};
      requestAnimationFrame(restore);
    }
  } catch (_) {}
  root.addEventListener('submit', e=>{
    if(e.defaultPrevented || e.target.method.toLowerCase()!=='post')return;
    const panel=e.target.closest('.rs-workflow,.rs-return-panel,.rs-journey-card');
    const selector=panel && (panel.matches('.rs-return-panel')?'.rs-return-panel':panel.matches('.rs-journey-card')?'.rs-journey-card':null);
    try{sessionStorage.setItem(key,JSON.stringify({y:scroller.scrollTop,time:Date.now(),panel:selector,top:selector?panel.getBoundingClientRect().top:null}));}catch(_){}
  });
})();
