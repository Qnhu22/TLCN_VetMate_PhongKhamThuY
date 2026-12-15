'use strict';
const shopScriptUrl = document.currentScript.src;
const shopFallback = new URL('../images/shop-placeholder.svg', shopScriptUrl).href;
document.querySelectorAll('.shop-photo img').forEach(img => {
  const fallback = () => { if (!img.dataset.fallback) { img.dataset.fallback = '1'; img.src = shopFallback; } };
  img.addEventListener('error', fallback);
  if (img.complete && !img.naturalWidth) fallback();
});
const shopHeader = document.querySelector('.public-sticky-header');
if (shopHeader) {
  const updateOffset = () => document.documentElement.style.setProperty('--shop-header-offset', `${Math.ceil(shopHeader.getBoundingClientRect().height) + 16}px`);
  updateOffset();
  if ('ResizeObserver' in window) new ResizeObserver(updateOffset).observe(shopHeader);
  window.addEventListener('resize', updateOffset);
}
let wishBusy = false, wishTimer;
function wishNotice(message) {
  let node = document.querySelector('.shop-wish-notice');
  if (!node) { node = document.createElement('div'); node.className='shop-wish-notice'; node.setAttribute('role','status'); document.body.append(node); }
  node.textContent=message; node.hidden=false; clearTimeout(wishTimer); wishTimer=setTimeout(()=>node.hidden=true,4500);
}
document.addEventListener('submit', async event => {
  const form=event.target.closest('form.shop-heart'); if (!form) return;
  event.preventDefault(); if (wishBusy) return; wishBusy=true;
  const actionUrl = form.getAttribute('action');
  const buttons = [...document.querySelectorAll('form.shop-heart')]
    .filter(f => f.getAttribute('action') === actionUrl);
  buttons.forEach(f=>f.querySelector('button').disabled=true);
  try {
    const response = await fetch(actionUrl, {
      method: 'POST',
      body: new FormData(form),
      headers: {
        'X-Requested-With': 'XMLHttpRequest'
      },
      credentials: 'same-origin'
    });
    if (response.status===401) { const data=await response.json(); location.assign(data.login_url); return; }
    if (!response.ok) throw Error();
    const data=await response.json();
    buttons.forEach(f=>{ f.elements.namedItem("action").value=data.saved?'remove':'add'; const b=f.querySelector('button'); b.setAttribute('aria-label',data.saved?'Bỏ yêu thích':'Lưu yêu thích'); b.querySelector('i').className=data.saved?'bi bi-heart-fill':'bi bi-heart'; if (!data.saved && f.elements.source.value==='wishlist') f.closest('.shop-card')?.remove(); });
    if (!data.saved && form.elements.source.value==='wishlist' && !document.querySelector('.shop-card')) { const grid=document.querySelector('.shop-grid'); const empty=document.createElement('p'); empty.className='shop-empty'; empty.textContent='Chưa có sản phẩm yêu thích.'; grid.append(empty); }
    wishNotice(data.saved?'Đã lưu sản phẩm yêu thích.':'Đã bỏ sản phẩm yêu thích.');
  } catch { wishNotice('Không thể cập nhật yêu thích. Vui lòng thử lại.'); }
  finally { wishBusy=false; buttons.forEach(f=>f.querySelector('button').disabled=false); }
});
