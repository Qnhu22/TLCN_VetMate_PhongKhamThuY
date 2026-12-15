/* =========================================================
   VETMATE SEASONAL SNOWFALL & TOGGLE (WINTER / NOEL)
   ========================================================= */
(() => {
    const layer = document.getElementById("vmSeasonLayer");
    const canvas = document.getElementById("vmSnowCanvas");
    const toggle = document.getElementById("vmSeasonToggle");
    if (!layer || !canvas || !toggle) return;

    const STORAGE_KEY = "vetmate-season-winter";
    const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    let enabled = localStorage.getItem(STORAGE_KEY) !== "off";
    let rafId = null;

    const ctx = canvas.getContext("2d");
    let width = 0;
    let height = 0;
    let flakes = [];

    function isDarkTheme() {
        return document.documentElement.dataset.theme === "dark";
    }

    function resize() {
        const dpr = Math.min(window.devicePixelRatio || 1, 2);
        width = window.innerWidth;
        height = window.innerHeight;
        canvas.width = Math.floor(width * dpr);
        canvas.height = Math.floor(height * dpr);
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

        const targetCount = Math.min(58, Math.max(24, Math.floor(width / 26)));
        if (flakes.length !== targetCount) {
            flakes = Array.from({ length: targetCount }, (_, idx) => ({
                x: Math.random() * width,
                y: Math.random() * height,
                r: 3.6 + Math.random() * 4.8,
                speedY: 0.45 + Math.random() * 1.05,
                drift: Math.random() * Math.PI * 2,
                driftSpeed: 0.01 + Math.random() * 0.02,
                angle: Math.random() * Math.PI * 2,
                spin: (Math.random() - 0.5) * 0.018,
                alpha: 0.45 + Math.random() * 0.45,
                kind: idx % 4 === 0 ? "sparkle" : "crystal",
            }));
        }
    }

    function drawSnowflake(f, strokeColor) {
        const r = f.r;
        ctx.save();
        ctx.translate(f.x, f.y);
        ctx.rotate(f.angle);
        ctx.strokeStyle = strokeColor;
        ctx.lineCap = "round";
        ctx.lineWidth = Math.max(1, r * 0.17);

        if (f.kind === "sparkle") {
            const arm = r * 0.85;
            ctx.beginPath();
            ctx.moveTo(-arm, 0);
            ctx.lineTo(arm, 0);
            ctx.moveTo(0, -arm);
            ctx.lineTo(0, arm);
            const diag = arm * 0.55;
            ctx.moveTo(-diag, -diag);
            ctx.lineTo(diag, diag);
            ctx.moveTo(-diag, diag);
            ctx.lineTo(diag, -diag);
            ctx.stroke();
            ctx.restore();
            return;
        }

        // Bông tuyết 6 cánh tinh thể
        ctx.beginPath();
        for (let i = 0; i < 3; i++) {
            const theta = (i * Math.PI) / 3;
            const cos = Math.cos(theta);
            const sin = Math.sin(theta);
            ctx.moveTo(-cos * r, -sin * r);
            ctx.lineTo(cos * r, sin * r);

            // Nhánh chữ V ở 2 đầu cánh tuyết
            const branchDist = r * 0.58;
            const branchLen = r * 0.32;
            for (const dir of [-1, 1]) {
                const bx = cos * branchDist * dir;
                const by = sin * branchDist * dir;
                const b1 = theta + (dir > 0 ? 0.55 : Math.PI - 0.55);
                const b2 = theta - (dir > 0 ? 0.55 : Math.PI - 0.55);
                ctx.moveTo(bx, by);
                ctx.lineTo(bx + Math.cos(b1) * branchLen, by + Math.sin(b1) * branchLen);
                ctx.moveTo(bx, by);
                ctx.lineTo(bx + Math.cos(b2) * branchLen, by + Math.sin(b2) * branchLen);
            }
        }
        ctx.stroke();
        ctx.restore();
    }

    function tick() {
        if (!enabled || reducedMotion || document.hidden) {
            rafId = null;
            return;
        }
        ctx.clearRect(0, 0, width, height);
        const dark = isDarkTheme();

        for (const f of flakes) {
            f.y += f.speedY;
            f.drift += f.driftSpeed;
            f.angle += f.spin;
            f.x += Math.sin(f.drift) * 0.55;

            if (f.y > height + 12) {
                f.y = -12;
                f.x = Math.random() * width;
            }
            if (f.x > width + 12) f.x = -12;
            if (f.x < -12) f.x = width + 12;

            const strokeColor = dark
                ? `rgba(241, 245, 249, ${f.alpha})`
                : `rgba(125, 194, 232, ${Math.min(0.95, f.alpha + 0.22)})`;
            drawSnowflake(f, strokeColor);
        }
        rafId = requestAnimationFrame(tick);
    }

    function syncUI() {
        layer.classList.toggle("is-off", !enabled);
        toggle.setAttribute("aria-pressed", String(enabled));
        const label = toggle.querySelector("span");
        if (label) label.textContent = enabled ? "Noel: Bật" : "Noel: Tắt";
        if (enabled && !reducedMotion && !rafId) {
            resize();
            rafId = requestAnimationFrame(tick);
        } else if (!enabled && rafId) {
            cancelAnimationFrame(rafId);
            rafId = null;
            ctx.clearRect(0, 0, width, height);
        }
    }

    toggle.addEventListener("click", () => {
        enabled = !enabled;
        localStorage.setItem(STORAGE_KEY, enabled ? "on" : "off");
        syncUI();
    });

    window.addEventListener("resize", () => {
        if (enabled) resize();
    });

    document.addEventListener("visibilitychange", () => {
        if (!document.hidden && enabled && !reducedMotion && !rafId) {
            rafId = requestAnimationFrame(tick);
        }
    });

    resize();
    syncUI();
})();
