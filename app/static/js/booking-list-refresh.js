(() => {
    "use strict";

    const page = document.querySelector(
        "[data-refresh-after-ms]"
    );

    if (!page) return;

    const rawDelay = page.dataset.refreshAfterMs;

    if (!rawDelay || !rawDelay.trim()) return;

    const delay = Number(rawDelay);

    if (!Number.isFinite(delay) || delay < 0) {
        return;
    }

    const form = page.querySelector(
        ".vm-booking-filters"
    );

    let dirty = false;
    let timer = null;
    let reloading = false;

    const deadline = Date.now() + delay;

    function clearTimer() {
        if (timer !== null) {
            window.clearTimeout(timer);
            timer = null;
        }
    }

    function markDirty() {
        dirty = true;
        clearTimer();
    }

    form?.addEventListener("input", markDirty);
    form?.addEventListener("change", markDirty);

    function check() {
        clearTimer();

        if (dirty || document.hidden || reloading) {
            return;
        }

        const remaining = deadline - Date.now();

        if (remaining <= 0) {
            reloading = true;

            // Giữ nguyên trang hiện tại và các bộ lọc.
            window.location.reload();

            return;
        }

        timer = window.setTimeout(
            check,
            Math.min(remaining, 2147483647)
        );
    }

    document.addEventListener(
        "visibilitychange",
        check
    );

    check();
})();