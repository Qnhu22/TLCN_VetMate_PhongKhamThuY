(() => {
    const header = document.querySelector('.public-sticky-header');
    const bar = header?.querySelector('.utility-bar');
    const backTop = document.getElementById('vmBackTop');

    if (header && bar) {
        // Keep the sticky header's layout height independent of scroll position.
        // Shrinking it at a scroll threshold can trigger scroll anchoring and oscillation.
        header.classList.remove('vm-compact');
        const measure = () => {
            header.style.setProperty('--vm-utility-height', `${bar.offsetHeight}px`);
        };
        measure();
        window.addEventListener('resize', measure);
        if ('ResizeObserver' in window) {
            new ResizeObserver(measure).observe(bar);
        }
    }

    if (backTop) {
        const update = () => { backTop.hidden = window.scrollY < 400; };
        update();
        window.addEventListener('scroll', update, { passive: true });
        backTop.addEventListener('click', () => window.scrollTo({
            top: 0,
            behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth'
        }));
    }
})();
