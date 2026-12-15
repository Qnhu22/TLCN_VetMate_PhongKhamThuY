(() => {
    const root = document.getElementById("rsPaymentRoot");
    if (!root) return;

    const qrUrlEndpoint = root.dataset.qrUrl;
    const statusEndpoint = root.dataset.statusUrl;
    const syncEndpoint = root.dataset.syncUrl;
    const csrfToken = root.dataset.csrf || "";
    let isPaid = root.dataset.isPaid === "1";

    const methodRadios = root.querySelectorAll('input[name="paid_via"]');
    const cashWrap = document.getElementById("rsCashConfirmWrap");
    const receivedCheckbox = document.getElementById("rsReceivedCheckbox");
    const sepayBox = document.getElementById("rsSepayBox");
    const paidBanner = document.getElementById("rsPaidBanner");
    const paidBannerText = document.getElementById("rsPaidBannerText");
    const methodGroup = document.getElementById("rsMethodGroup");
    const submitBtn = document.getElementById("rsCompleteBtn");

    const generateBtn = document.getElementById("rsGenerateQrBtn");
    const syncBtn = document.getElementById("rsSyncSepayBtn");
    const qrResult = document.getElementById("rsQrResult");
    const qrImg = document.getElementById("rsQrImage");
    const qrBank = document.getElementById("rsQrBank");
    const qrAccount = document.getElementById("rsQrAccount");
    const qrAccountNameRow = document.getElementById("rsQrAccountNameRow");
    const qrAccountName = document.getElementById("rsQrAccountName");
    const qrAmount = document.getElementById("rsQrAmount");
    const qrRef = document.getElementById("rsQrRef");
    const copyRefBtn = document.getElementById("rsCopyRefBtn");
    const sepayFeedback = document.getElementById("rsSepayFeedback");

    let pollTimer = null;
    let switching = false;
    const handed = root.querySelector('input[name="handed"]');
    function updateComplete() {
        submitBtn.disabled = switching || !(handed.checked && (isPaid || (selectedMethod() === "CASH" && receivedCheckbox.checked)));
    }
    handed.addEventListener("change", updateComplete);
    receivedCheckbox.addEventListener("change", updateComplete);

    function formatMoney(val) {
        const num = Math.round(Number(val) || 0);
        return num.toLocaleString("vi-VN") + " đ";
    }

    function setFeedback(message, kind = "info") {
        if (!sepayFeedback) return;
        sepayFeedback.textContent = message;
        sepayFeedback.dataset.kind = kind;
    }

    function selectedMethod() {
        const checked = root.querySelector('input[name="paid_via"]:checked');
        return checked ? checked.value : "CASH";
    }

    function stopPolling() {
        if (pollTimer) {
            clearInterval(pollTimer);
            pollTimer = null;
        }
    }

    function startPolling() {
        if (pollTimer || isPaid || !statusEndpoint) return;
        pollTimer = setInterval(async () => {
            if (document.hidden || isPaid || selectedMethod() !== "TRANSFER") return;
            try {
                const res = await fetch(statusEndpoint, {
                    headers: { Accept: "application/json" },
                    cache: "no-store",
                });
                if (!res.ok) return;
                const data = await res.json();
                if (data.paid) {
                    markAsPaid(data);
                }
            } catch (_) {
                // Ignore transient network errors during background polling.
            }
        }, 3000);
    }

    function renderPaymentData(payment) {
        if (!payment || !qrResult) return;
        qrResult.hidden = false;
        if (generateBtn) generateBtn.hidden = true;
        if (qrImg && payment.qrUrl) {
            qrImg.src = payment.qrUrl;
        }
        if (qrBank) qrBank.textContent = payment.bankCode || "—";
        if (qrAccount) qrAccount.textContent = payment.accountNumber || "—";
        if (qrAccountNameRow && qrAccountName) {
            if (payment.accountName) {
                qrAccountNameRow.hidden = false;
                qrAccountName.textContent = payment.accountName;
            } else {
                qrAccountNameRow.hidden = true;
            }
        }
        if (qrAmount) qrAmount.textContent = formatMoney(payment.expectedAmount);
        if (qrRef) qrRef.textContent = payment.paymentRef || "";
    }

    function markAsPaid(data) {
        isPaid = true;
        stopPolling();
        if (methodGroup) methodGroup.hidden = true;
        if (cashWrap) cashWrap.hidden = true;
        if (receivedCheckbox) {
            receivedCheckbox.required = false;
            receivedCheckbox.disabled = true;
        }
        if (sepayBox) sepayBox.hidden = true;
        if (paidBanner) {
            paidBanner.hidden = false;
            if (paidBannerText) {
                const amt = data && data.paidAmount != null ? formatMoney(data.paidAmount) : "";
                paidBannerText.textContent = amt
                    ? `Đã xác nhận thanh toán chuyển khoản (${amt}). Hãy kiểm tra bàn giao hàng để hoàn tất.`
                    : "Đã xác nhận thanh toán chuyển khoản. Hãy kiểm tra bàn giao hàng để hoàn tất.";
            }
        }
        updateComplete();
    }

    function syncMethodUI() {
        if (isPaid) {
            markAsPaid(null);
            return;
        }
        const method = selectedMethod();
        const isTransfer = method === "TRANSFER";

        if (cashWrap) cashWrap.hidden = isTransfer;
        if (receivedCheckbox) {
            receivedCheckbox.required = !isTransfer;
            receivedCheckbox.disabled = isTransfer;
        }
        if (sepayBox) sepayBox.hidden = !isTransfer;
        updateComplete();

        if (isTransfer) {
            if (qrResult && !qrResult.hidden) {
                startPolling();
            }
        } else {
            stopPolling();
        }
    }

    async function generateQr() {
        if (!qrUrlEndpoint || !generateBtn) return;
        if (switching) return;
        switching = true;
        methodRadios.forEach(r => r.disabled = true);
        updateComplete();
        generateBtn.disabled = true;
        setFeedback("Đang tạo mã QR VietQR...", "info");
        try {
            const res = await fetch(qrUrlEndpoint, {
                method: "POST",
                headers: {
                    "X-CSRF-Token": csrfToken,
                    Accept: "application/json",
                },
            });
            const data = await res.json();
            if (!res.ok || !data.ok) {
                setFeedback(data.error || "Không thể tạo mã QR.", "error");
                return;
            }
            if (data.paid) {
                markAsPaid(data);
                return;
            }
            renderPaymentData(data.payment);
            setFeedback("Đang chờ khách quét QR chuyển khoản... (tự động kiểm tra mỗi 3 giây)", "info");
            startPolling();
        } catch (_) {
            setFeedback("Lỗi kết nối khi tạo mã QR.", "error");
        } finally {
            generateBtn.disabled = false;
            switching = false;
            methodRadios.forEach(r => r.disabled = false);
            updateComplete();
        }
    }

    async function manualSync() {
        if (!syncEndpoint || !syncBtn) return;
        syncBtn.disabled = true;
        setFeedback("Đang kiểm tra giao dịch từ SePay...", "info");
        try {
            const res = await fetch(syncEndpoint, {
                method: "POST",
                headers: {
                    "X-CSRF-Token": csrfToken,
                    Accept: "application/json",
                },
            });
            const data = await res.json();
            if (!res.ok || !data.ok) {
                setFeedback(data.error || "Không thể kiểm tra giao dịch.", "error");
                return;
            }
            if (data.paid) {
                markAsPaid(data);
            } else {
                setFeedback(data.message || "Chưa thấy giao dịch khớp mã đơn.", "warning");
            }
        } catch (_) {
            setFeedback("Lỗi kết nối khi kiểm tra giao dịch.", "error");
        } finally {
            syncBtn.disabled = false;
        }
    }

    methodRadios.forEach((radio) => {
        radio.addEventListener("change", async () => {
            if (switching || isPaid) return;
            if (receivedCheckbox) receivedCheckbox.checked = false;
            if (selectedMethod() === "TRANSFER") {
                syncMethodUI();
                await generateQr();
                return;
            }
            switching = true;
            methodRadios.forEach(r => r.disabled = true);
            stopPolling();
            updateComplete();
            try {
                const res = await fetch(root.dataset.cancelUrl, {method:"POST", headers:{"X-CSRF-Token":csrfToken, Accept:"application/json"}});
                const data = await res.json();
                if (!res.ok || !data.ok) throw new Error(data.error || "Không thể đổi phương thức.");
                if (data.paid) { markAsPaid(data); return; }
                qrResult.hidden = true;
                if (generateBtn) generateBtn.hidden = false;
                syncMethodUI();
            } catch (e) {
                methodRadios.forEach(r => r.checked = r.value === "TRANSFER");
                syncMethodUI();
                setFeedback(e.message, "error");
            } finally {
                switching = false;
                methodRadios.forEach(r => r.disabled = false);
                updateComplete();
            }
        });
    });

    if (generateBtn) generateBtn.addEventListener("click", generateQr);
    if (syncBtn) syncBtn.addEventListener("click", manualSync);

    if (copyRefBtn && qrRef) {
        copyRefBtn.addEventListener("click", async () => {
            const text = qrRef.textContent.trim();
            if (!text || !navigator.clipboard) return;
            try {
                await navigator.clipboard.writeText(text);
                copyRefBtn.textContent = "Đã chép";
                setTimeout(() => {
                    copyRefBtn.textContent = "Sao chép";
                }, 1500);
            } catch (_) {
                // Clipboard unavailable.
            }
        });
    }

    if (qrResult && !qrResult.hidden && generateBtn) generateBtn.hidden = true;
    syncMethodUI();
})();

(() => {
    const shipModeGroup = document.getElementById("rsShipModeGroup");
    const manualFields = document.getElementById("rsManualShipFields");
    const carrierInput = document.getElementById("rsCarrierInput");
    const trackingInput = document.getElementById("rsTrackingInput");
    if (!shipModeGroup || !manualFields) return;

    function syncShipMode() {
        const checked = shipModeGroup.querySelector('input[name="ship_mode"]:checked');
        const isManual = !checked || checked.value === "manual";
        manualFields.hidden = !isManual;
        [carrierInput, trackingInput].forEach((inp) => {
            if (!inp) return;
            inp.disabled = !isManual;
            inp.required = isManual;
        });
    }

    shipModeGroup.querySelectorAll('input[name="ship_mode"]').forEach((r) => {
        r.addEventListener("change", syncShipMode);
    });
    syncShipMode();
})();
