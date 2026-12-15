(() => {
    const root = document.getElementById("vmCustomerSepayRoot");
    if (!root) return;

    const statusUrl = root.dataset.statusUrl;
    const syncUrl = root.dataset.syncUrl;
    const switchCodUrl = root.dataset.switchCodUrl;
    const csrf = root.dataset.csrf || "";
    const expiresRaw = root.dataset.expiresAt;

    const countdownEl = document.getElementById("vmSepayCountdown");
    const msgEl = document.getElementById("vmCustomerSepayMsg");
    const syncBtn = document.getElementById("vmCustomerSyncBtn");
    const switchBtn = document.getElementById("vmSwitchCodBtn");
    const copyBtn = document.getElementById("vmCopySepayRef");
    const refEl = document.getElementById("vmCustomerSepayRef");

    let expiresMs = expiresRaw ? Date.parse(expiresRaw) : Date.now();
    let done = false;
    let checking = false;
    let syncing = false;

    function formatTime(sec) {
        const s = Math.max(0, Math.floor(sec));
        const m = String(Math.floor(s / 60)).padStart(2, "0");
        const r = String(s % 60).padStart(2, "0");
        return `${m}:${r}`;
    }

    function updateCountdown() {
        if (!countdownEl || done) return;
        const sec = Math.max(0, Math.floor((expiresMs - Date.now()) / 1000));
        countdownEl.textContent = formatTime(sec);
        if (sec === 0) {
            checkStatus();
        }
    }

    async function checkStatus() {
        if (done || checking || syncing || !statusUrl) return;
        checking = true;
        try {
            const res = await fetch(statusUrl, {
                headers: { Accept: "application/json" },
                cache: "no-store",
            });
            if (!res.ok) return;
            const data = await res.json();
            if (done || syncing) return;
            if (typeof data.remainingSeconds === "number") {
                expiresMs = Date.now() + data.remainingSeconds * 1000;
            }
            if (data.reviewRequired) {
                done = true;
                location.reload();
                return;
            }
            if (data.paid) {
                done = true;
                if (msgEl) msgEl.textContent = "Đã xác nhận thanh toán thành công! Đang cập nhật đơn hàng...";
                setTimeout(() => location.reload(), 800);
            } else if (data.expired) {
                done = true;
                if (msgEl) msgEl.textContent = "Đơn hàng đã quá hạn thanh toán 15 phút và tự động hủy.";
                setTimeout(() => location.reload(), 1000);
            }
        } catch (_) {
            // Ignore transient polling failures.
        } finally { checking = false; }
    }

    if (syncBtn) {
        syncBtn.addEventListener("click", async () => {
            if (done || syncing) return;
            syncing = true;
            if (switchBtn) switchBtn.disabled = true;
            syncBtn.disabled = true;
            if (msgEl) msgEl.textContent = "Đang kiểm tra giao dịch từ SePay...";
            try {
                const res = await fetch(syncUrl, {
                    method: "POST",
                    headers: {
                        "Content-Type": "application/json",
                        "X-CSRF-Token": csrf,
                    },
                    body: JSON.stringify({}),
                });
                const data = await res.json();
                if (!res.ok) throw new Error(data.error || "Không thể kiểm tra giao dịch lúc này.");
                if (data.reviewRequired) {
                done = true;
                location.reload();
                return;
            }
            if (data.paid) {
                    done = true;
                    if (msgEl) msgEl.textContent = data.message || "Đã xác nhận thanh toán!";
                    setTimeout(() => location.reload(), 800);
                } else if (data.expired) {
                    done = true;
                    if (msgEl) msgEl.textContent = data.message || "Đơn đã quá hạn thanh toán.";
                    setTimeout(() => location.reload(), 1000);
                } else {
                    if (msgEl) msgEl.textContent = data.error || data.message || "Chưa thấy giao dịch khớp mã đơn.";
                }
            } catch (err) {
                if (msgEl) msgEl.textContent = err.message || "Không thể kiểm tra giao dịch lúc này.";
            } finally {
                syncing = false;
                syncBtn.disabled = done;
                if (switchBtn) switchBtn.disabled = done;
            }
        });
    }

    if (switchBtn) {
        switchBtn.addEventListener("click", async () => {
            if (done || !confirm("Chuyển đơn hàng sang thanh toán khi nhận hàng (COD)?")) return;
            switchBtn.disabled = true;
            try {
                const res = await fetch(switchCodUrl, {
                    method: "POST",
                    headers: {
                        "Content-Type": "application/json",
                        "X-CSRF-Token": csrf,
                    },
                    body: JSON.stringify({}),
                });
                const data = await res.json();
                if (!res.ok) {
                    if (msgEl) msgEl.textContent = data.error || "Không thể chuyển sang COD.";
                    if (res.status === 409) setTimeout(() => location.reload(), 1000);
                    return;
                }
                done = true;
                location.reload();
            } catch (_) {
                if (msgEl) msgEl.textContent = "Lỗi kết nối khi đổi phương thức thanh toán.";
            } finally {
                switchBtn.disabled = false;
            }
        });
    }

    if (copyBtn && refEl) {
        copyBtn.addEventListener("click", async () => {
            const text = refEl.textContent.trim();
            if (!text || !navigator.clipboard) return;
            try {
                await navigator.clipboard.writeText(text);
                copyBtn.textContent = "Đã chép";
                setTimeout(() => (copyBtn.textContent = "Sao chép"), 1500);
            } catch (_) {}
        });
    }

    updateCountdown();
    setInterval(updateCountdown, 1000);
    setInterval(() => {
        if (!document.hidden && !done) checkStatus();
    }, 3000);
})();
