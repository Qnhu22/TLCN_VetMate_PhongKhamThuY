/* Lucian UX/UI Prompt #449 · MIT License (c) 2026 Seokwoooo · https://lucianlabs.dev/uxui-prompt/#449 */
document.addEventListener("DOMContentLoaded", () => {
    const STORAGE_KEY = "vetmate-u449-nav";

    const getStepWidth = (sl) => {
        const firstSlot = sl.querySelector(".u449-n");
        const w = firstSlot ? firstSlot.getBoundingClientRect().width : 32;
        return w + 2;
    };

    let prevState = null;
    try {
        const raw = window.sessionStorage.getItem(STORAGE_KEY);
        if (raw) {
            prevState = JSON.parse(raw);
            window.sessionStorage.removeItem(STORAGE_KEY);
        }
    } catch (_) {
        prevState = null;
    }

    document.querySelectorAll(".ux.u449").forEach((root, rootIndex) => {
        const sl = root.querySelector(".u449-sl");
        const pill = root.querySelector(".u449-pill");
        if (!sl || !pill) return;

        const step = getStepWidth(sl);
        const currentEl = sl.querySelector('.u449-n[aria-current="page"]');
        const slots = [...sl.querySelectorAll(".u449-n")];
        const currentSlotIdx = currentEl ? slots.indexOf(currentEl) : 0;
        const currentPage = Number(root.dataset.page || (currentEl ? currentEl.dataset.v : 1)) || 1;
        const targetX = Math.max(0, currentSlotIdx) * step;

        const shouldAnimate =
            prevState &&
            prevState.path === window.location.pathname &&
            prevState.rootIndex === rootIndex &&
            prevState.page !== currentPage;

        if (shouldAnimate && Array.isArray(prevState.values)) {
            const oldX = Math.max(0, prevState.slotIdx) * step;
            const isBack = currentPage < prevState.page;
            pill.style.transition = "none";
            pill.style.setProperty("--x", `${oldX}px`);

            slots.forEach((slot, idx) => {
                const oldVal = prevState.values[idx];
                const newVal = slot.getAttribute("data-v") ?? "";
                if (oldVal !== undefined && String(oldVal) !== String(newVal)) {
                    const currentSpan = slot.querySelector("span");
                    if (!currentSpan) return;
                    const outSpan = document.createElement("span");
                    outSpan.textContent = oldVal === "" ? "…" : String(oldVal);
                    outSpan.className = "is-out";
                    slot.classList.toggle("is-back", isBack);
                    currentSpan.classList.add("is-in");
                    slot.appendChild(outSpan);
                    window.setTimeout(() => {
                        if (outSpan.isConnected) outSpan.remove();
                    }, 320);
                }
            });

            window.requestAnimationFrame(() => {
                window.requestAnimationFrame(() => {
                    pill.style.transition = "";
                    pill.style.setProperty("--x", `${targetX}px`);
                    pill.classList.remove("is-sq");
                    void pill.offsetWidth;
                    pill.classList.add("is-sq");
                });
            });
        } else {
            pill.style.setProperty("--x", `${targetX}px`);
        }

        root.querySelectorAll("a.u449-n, a.u449-ar").forEach((link) => {
            link.addEventListener("click", () => {
                try {
                    window.sessionStorage.setItem(
                        STORAGE_KEY,
                        JSON.stringify({
                            path: window.location.pathname,
                            rootIndex,
                            page: currentPage,
                            slotIdx: currentSlotIdx,
                            values: slots.map((s) => s.getAttribute("data-v") ?? ""),
                        })
                    );
                } catch (_) {}
            });
        });
    });
});
