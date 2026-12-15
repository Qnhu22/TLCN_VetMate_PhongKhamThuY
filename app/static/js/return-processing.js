(() => {
    const fmt = (n) => Math.round(Number(n) || 0).toLocaleString("vi-VN") + " đ";

    // 1. Receive Form: live unreceived calculation & block 0 total
    const receiveForm = document.getElementById("rsReturnReceiveForm");
    if (receiveForm) {
        const warn = document.getElementById("rsReceiveWarning");
        const submitBtn = document.getElementById("rsReceiveSubmitBtn");

        function updateReceive() {
            let totalRec = 0;
            receiveForm.querySelectorAll("[data-receive-item]").forEach((row) => {
                const approved = Number(row.dataset.approved || 0);
                const inp = row.querySelector("[data-received-input]");
                const out = row.querySelector("[data-unreceived-display]");
                const val = Math.max(0, Math.min(approved, Math.floor(Number(inp?.value || 0))));
                if (out) out.textContent = String(approved - val);
                totalRec += val;
            });
            if (warn) warn.hidden = totalRec > 0;
            if (submitBtn) submitBtn.disabled = totalRec <= 0;
        }

        receiveForm.addEventListener("input", updateReceive);
        receiveForm.addEventListener("change", updateReceive);
        updateReceive();
    }

    // 2. Inspection Form: auto-suggestion, 4-bucket validation, mixed correct/wrong-product groups & live refund
    const form = document.getElementById("rsReturnInspectForm");
    if (form) {
        const paidMax = Number(form.dataset.paid || 0);
        const actualCause = document.getElementById("rsActualCause");
        const dispWrap = document.getElementById("rsDispositionWrap");
        const dispSelect = document.getElementById("rsDispositionSelect");
        const notePreview = document.getElementById("rsAutoNotePreview");
        const errBox = document.getElementById("rsInspectError");
        const submitBtn = document.getElementById("rsInspectSubmitBtn");
        const confirmCheck = document.getElementById("rsInspectConfirm");
        const elElig = document.getElementById("rsCalcEligible");
        const elInelig = document.getElementById("rsCalcIneligible");
        const elFinal = document.getElementById("rsCalcFinal");

        let allBatches = [];
        try {
            allBatches = JSON.parse(document.getElementById("rsAllBatchesJson")?.textContent || "[]");
        } catch {
            allBatches = [];
        }
        let priorAdjustments = [];
        try {
            priorAdjustments = JSON.parse(document.getElementById("rsPriorAdjJson")?.textContent || "[]");
        } catch {
            priorAdjustments = [];
        }

        const uniqueProducts = [];
        const seenPid = new Set();
        allBatches.forEach((b) => {
            if (!seenPid.has(b.productID)) {
                seenPid.add(b.productID);
                uniqueProducts.push({ id: b.productID, name: b.productName, code: b.productCode });
            }
        });

        const nonRestockCauses = new Set(["DEFECT", "EXPIRED", "OWNER_DAMAGED"]);
        const causeLabels = {
            DEFECT: "Sản phẩm lỗi",
            EXPIRED: "Sản phẩm hết hạn",
            WRONG: "Giao sai sản phẩm",
            DESCRIPTION: "Sai mô tả",
            OWNER_ELIGIBLE: "Đủ ĐK bán lại",
            OWNER_DAMAGED: "Khách làm hư hỏng",
            MISSING: "Thiếu số lượng",
            OTHER: "Nguyên nhân khác",
        };

        function getCardReceived(card) {
            const legacyInp = card.querySelector("[data-legacy-received]");
            if (legacyInp) {
                if (legacyInp.value.trim() === "") return null;
                return Math.max(0, Math.min(Number(card.dataset.approved || 0), Math.floor(Number(legacyInp.value))));
            }
            return Number(card.dataset.received || 0);
        }

        function applySuggestion(card, cause) {
            const rec = getCardReceived(card);
            let lots = [];
            try {
                lots = JSON.parse(card.dataset.lots || "[]");
            } catch {}
            const hasEligibleLot = lots.some((l) => l.eligible && Number(l.remaining_returnable || 0) > 0);

            const restockInp = card.querySelector('[data-bucket="restock"]');
            const rnrInp = card.querySelector('[data-bucket="refund_no_restock"]');
            const inelInp = card.querySelector('[data-bucket="ineligible"]');
            const corrInp = card.querySelector("[data-correct-qty]");
            const wrongInp = card.querySelector("[data-wrong-qty]");

            if (cause === "WRONG") {
                if (corrInp) corrInp.value = 0;
                if (wrongInp) wrongInp.value = rec;
                const list = card.querySelector("[data-wrong-groups-list]");
                if (list && list.children.length === 0 && rec > 0) {
                    addWrongGroupRow(card, rec);
                }
            } else if (cause === "DEFECT" || cause === "EXPIRED" || cause === "DESCRIPTION") {
                if (restockInp) restockInp.value = 0;
                if (rnrInp) rnrInp.value = rec;
                if (inelInp) inelInp.value = 0;
            } else if (cause === "OWNER_ELIGIBLE") {
                if (restockInp) restockInp.value = hasEligibleLot ? rec : 0;
                if (rnrInp) rnrInp.value = hasEligibleLot ? 0 : rec;
                if (inelInp) inelInp.value = 0;
            } else if (cause === "OWNER_DAMAGED") {
                if (restockInp) restockInp.value = 0;
                if (rnrInp) rnrInp.value = 0;
                if (inelInp) inelInp.value = rec;
            } else if (cause === "MISSING" || cause === "OTHER") {
                if (restockInp) restockInp.value = 0;
                if (rnrInp) rnrInp.value = 0;
                if (inelInp) inelInp.value = 0;
            }
        }

        function addWrongGroupRow(card, defaultQty = 1) {
            const list = card.querySelector("[data-wrong-groups-list]");
            if (!list) return;
            let origLots = [];
            try {
                origLots = JSON.parse(card.dataset.lots || "[]");
            } catch {}

            const row = document.createElement("div");
            row.className = "vm-rr-wrong-group";

            const prodOpts = ['<option value="">Chọn sản phẩm thực giao</option>']
                .concat(uniqueProducts.map((p) => `<option value="${p.id}">${p.name} (${p.code})</option>`))
                .join("");

            const origOpts = (origLots.length > 1 ? ['<option value="">Chọn lô gốc bị trừ nhầm</option>'] : [])
                .concat(
                    origLots.map(
                        (l) =>
                            `<option value="${l.batchID}">${l.lotNumber} (Xuất: ${l.quantity}, Còn ĐC: ${l.remaining_adjustable})</option>`
                    )
                )
                .join("");

            row.innerHTML = `
                <div class="vm-rr-wg-head">
                    <strong>Nhóm sản phẩm giao nhầm</strong>
                    <button type="button" class="rs-link vm-rr-wg-remove" title="Xóa nhóm" aria-label="Xóa nhóm">×</button>
                </div>
                <div class="vm-rr-item-extra">
                    <label>Sản phẩm thực giao
                        <select data-wg-product required>${prodOpts}</select>
                    </label>
                    <label>Lô thực giao
                        <select data-wg-batch required><option value="">Chọn lô thực giao</option></select>
                    </label>
                </div>
                <div class="vm-rr-bucket-grid">
                    <label><span>SL giao nhầm</span><input type="number" min="1" value="${defaultQty}" data-wg-qty required></label>
                    <label><span>Đủ ĐK bán lại</span><input type="number" min="0" value="${defaultQty}" data-wg-good required></label>
                    <label><span>Không đủ ĐK bán lại</span><input type="number" min="0" value="0" data-wg-damaged required></label>
                    <label><span>SL hoàn tiền</span><input type="number" min="0" value="${defaultQty}" data-wg-refund required></label>
                </div>
                <div class="vm-rr-item-extra">
                    <label>Lô gốc bị trừ nhầm
                        <select data-wg-orig-batch>${origOpts || '<option value="">Không có lô xuất</option>'}</select>
                    </label>
                    <label>Đối soát kho
                        <select data-wg-mode>
                            <option value="PENDING_REVIEW">Chưa rõ lô / giữ trạng thái cần đối soát</option>
                            <option value="APPLY">Áp dụng điều chỉnh kho ngay</option>
                        </select>
                    </label>
                </div>
                <div class="vm-rr-item-extra">
                    <label>SL lô gốc đã ĐC trước
                        <input type="number" min="0" value="0" data-wg-prior-adj>
                    </label>
                    <label>SL lô thực giao đã trừ trước
                        <input type="number" min="0" value="0" data-wg-prior-deduct>
                    </label>
                </div>
                <label>Giao dịch cộng lô gốc (nếu có)
                    <select data-wg-prior-tx>
                        <option value="">Không có giao dịch điều chỉnh trước</option>
                        ${priorAdjustments.filter(a => a.quantityChange > 0).map((a) => `<option value="${a.transactionID}">#${a.transactionID} · ${a.productName} (${a.lotNumber}) · ${a.quantityChange > 0 ? "+" : ""}${a.quantityChange}</option>`).join("")}
                    </select>
                </label>
                <label>Giao dịch giảm lô thực giao (nếu có)
                    <select data-wg-prior-actual-tx>
                        <option value="">Không có giao dịch điều chỉnh trước</option>
                        ${priorAdjustments.filter(a => a.quantityChange < 0).map((a) => `<option value="${a.transactionID}">#${a.transactionID} · ${a.productName} (${a.lotNumber}) · ${a.quantityChange > 0 ? "+" : ""}${a.quantityChange}</option>`).join("")}
                    </select>
                </label>
                <label>Ghi chú đối soát (tùy chọn)
                    <input type="text" maxlength="300" data-wg-note placeholder="Ghi chú lô/tình trạng thực tế">
                </label>
            `;

            const prodSel = row.querySelector("[data-wg-product]");
            const batchSel = row.querySelector("[data-wg-batch]");
            prodSel.addEventListener("change", () => {
                const chosen = Number(prodSel.value || 0);
                const opts = ['<option value="">Chọn lô thực giao</option>'];
                allBatches
                    .filter((b) => Number(b.productID) === chosen)
                    .forEach((b) => {
                        opts.push(
                            `<option value="${b.batchID}">Lô ${b.lotNumber} · Tồn: ${b.book_stock}${b.expiryDate ? " · HSD: " + b.expiryDate : ""}</option>`
                        );
                    });
                batchSel.innerHTML = opts.join("");
            });

            row.querySelector(".vm-rr-wg-remove").addEventListener("click", () => {
                row.remove();
                updateInspection();
            });

            list.appendChild(row);
        }

        form.querySelectorAll("[data-add-wrong-group]").forEach((btn) => {
            btn.addEventListener("click", () => {
                const card = btn.closest("[data-inspect-item]");
                const target = Number(card.querySelector("[data-wrong-qty]")?.value || 0);
                let cur = 0;
                card.querySelectorAll("[data-wg-qty]").forEach((inp) => (cur += Number(inp.value || 0)));
                addWrongGroupRow(card, Math.max(1, target - cur));
                updateInspection();
            });
        });

        if (actualCause) {
            actualCause.addEventListener("change", () => {
                if (confirmCheck) confirmCheck.checked = false;
                form.querySelectorAll("[data-inspect-item]").forEach((card) => {
                    const itemCauseSel = card.querySelector("[data-item-cause]");
                    if (!itemCauseSel || !itemCauseSel.value) {
                        applySuggestion(card, actualCause.value);
                    }
                });
                updateInspection();
            });
        }

        form.querySelectorAll("[data-item-cause]").forEach((sel) => {
            sel.addEventListener("change", () => {
                if (confirmCheck) confirmCheck.checked = false;
                const card = sel.closest("[data-inspect-item]");
                const eff = sel.value || actualCause?.value || "";
                applySuggestion(card, eff);
                updateInspection();
            });
        });

        function updateInspection() {
            let valid = true;
            let totalRestock = 0;
            let totalRnr = 0;
            let totalWrong = 0;
            let totalInelig = 0;
            let totalShortage = 0;
            let totalMiss = 0;
            let totalApproved = 0;
            let totalRec = 0;
            let eligibleMoney = 0;
            let ineligibleMoney = 0;
            const errors = [];

            form.querySelectorAll("[data-inspect-item]").forEach((card) => {
                const approved = Number(card.dataset.approved || 0);
                const recRaw = getCardReceived(card);
                const rec = recRaw === null ? 0 : recRaw;
                const price = Number(card.dataset.price || 0);
                const net = q => Math.floor(Number(card.dataset.paidLine)*q/Number(card.dataset.purchased));
                const unrec = approved - rec;

                totalApproved += approved;
                totalRec += rec;

                const recBadge = card.querySelector("[data-rec-badge]");
                if (recBadge) recBadge.textContent = recRaw === null ? "Chưa nhập" : String(rec);

                const unrecBox = card.querySelector("[data-unreceived-box]");
                const unrecTotalEl = card.querySelector("[data-unrec-total]");
                const shortageInp = card.querySelector("[data-shortage-input]");
                const missingDisp = card.querySelector("[data-missing-display]");
                const missingBucket = card.querySelector("[data-missing-bucket]");
                if (unrecBox) unrecBox.hidden = unrec <= 0;
                if (unrecTotalEl) unrecTotalEl.textContent = String(unrec);
                if (shortageInp) shortageInp.max = String(unrec);
                const shortage = Math.max(0, Math.min(unrec, Math.floor(Number(shortageInp?.value || 0))));
                const missing = unrec - shortage;
                if (missingDisp) missingDisp.textContent = String(missing);
                if (missingBucket) missingBucket.textContent = String(unrec);

                totalShortage += shortage;
                totalMiss += missing;

                const itemCauseSel = card.querySelector("[data-item-cause]");
                const effCause = (itemCauseSel?.value || actualCause?.value || "").trim();
                const effLabel = card.querySelector("[data-eff-cause-label]");
                if (effLabel) effLabel.textContent = causeLabels[effCause] || "Chưa chọn nguyên nhân";

                const normalMode = card.querySelector("[data-normal-mode]");
                const wrongMode = card.querySelector("[data-wrong-mode]");
                const normalLots = card.querySelector("[data-normal-lots]");
                const restockInp = card.querySelector('[data-bucket="restock"]');
                const rnrInp = card.querySelector('[data-bucket="refund_no_restock"]');
                const inelInp = card.querySelector('[data-bucket="ineligible"]');

                let cardValid = recRaw !== null;
                if (recRaw === null) {
                    errors.push("Vui lòng nhập số lượng thực nhận cho đơn tiếp nhận cũ.");
                }
                let cardRefundQty = shortage;

                if (effCause === "WRONG") {
                    if (normalMode) normalMode.hidden = true;
                    if (wrongMode) wrongMode.hidden = false;

                    const corrInp = card.querySelector("[data-correct-qty]");
                    const wrongInp = card.querySelector("[data-wrong-qty]");
                    const corrQty = Math.max(0, Math.floor(Number(corrInp?.value || 0)));
                    const wrongQty = Math.max(0, Math.floor(Number(wrongInp?.value || 0)));

                    if (corrQty + wrongQty !== rec) {
                        cardValid = false;
                        errors.push("Tổng SL giao đúng và giao nhầm phải bằng SL thực nhận.");
                    }

                    // Sync Phần A (giao đúng)
                    const corrPart = card.querySelector("[data-correct-part]");
                    const corrCount = card.querySelector("[data-correct-count]");
                    const corrCauseSel = card.querySelector("[data-correct-cause]");
                    const cRestock = card.querySelector('[data-correct-bucket="restock"]');
                    const cRnr = card.querySelector('[data-correct-bucket="refund_no_restock"]');
                    const cInel = card.querySelector('[data-correct-bucket="ineligible"]');
                    const corrMoney = card.querySelector("[data-correct-money]");

                    if (corrPart) corrPart.hidden = corrQty === 0;
                    if (corrCount) corrCount.textContent = String(corrQty);
                    if (normalLots) normalLots.hidden = corrQty === 0;

                    let cr = 0, cnr = 0, ci = 0;
                    if (corrQty > 0) {
                        cr = Number(cRestock?.value || 0);
                        cnr = Number(cRnr?.value || 0);
                        ci = Number(cInel?.value || 0);
                        if (cr + cnr + ci !== corrQty) {
                            cardValid = false;
                            errors.push("Phân loại phần hàng giao đúng chưa khớp số lượng.");
                        }
                        if (cr > 0 && nonRestockCauses.has(corrCauseSel?.value || "")) {
                            cardValid = false;
                            errors.push("Hàng giao đúng bị lỗi/hết hạn/hư hỏng không được nhập lại kho.");
                        }
                    }
                    if (restockInp) restockInp.value = String(cr);
                    if (rnrInp) rnrInp.value = String(cnr);
                    if (inelInp) inelInp.value = String(ci);
                    if (corrMoney) corrMoney.textContent = fmt(net(cr + cnr));

                    totalRestock += cr;
                    totalRnr += cnr;
                    totalInelig += ci;
                    cardRefundQty += cr + cnr;

                    // Sync Phần B (giao nhầm)
                    const wrongPart = card.querySelector("[data-wrong-part]");
                    if (wrongPart) wrongPart.hidden = wrongQty === 0;
                    const allocEl = card.querySelector("[data-wrong-alloc]");
                    const targetEl = card.querySelector("[data-wrong-target]");
                    const addBtn = card.querySelector("[data-add-wrong-group]");
                    const hiddenJson = card.querySelector("[data-wrong-groups-json]");
                    const list = card.querySelector("[data-wrong-groups-list]");

                    const groups = [];
                    let allocSum = 0;
                    let wrongRefund = 0;
                    let wrongInelig = 0;
                    if (list) {
                        list.querySelectorAll(".vm-rr-wrong-group").forEach((gRow) => {
                            const apid = gRow.querySelector("[data-wg-product]")?.value || "";
                            const abid = gRow.querySelector("[data-wg-batch]")?.value || "";
                            const gQty = Number(gRow.querySelector("[data-wg-qty]")?.value || 0);
                            const gGood = Number(gRow.querySelector("[data-wg-good]")?.value || 0);
                            const gDam = Number(gRow.querySelector("[data-wg-damaged]")?.value || 0);
                            const gRef = Number(gRow.querySelector("[data-wg-refund]")?.value || 0);
                            const obid = gRow.querySelector("[data-wg-orig-batch]")?.value || "";
                            const mode = gRow.querySelector("[data-wg-mode]")?.value || "PENDING_REVIEW";
                            const priorAdj = Number(gRow.querySelector("[data-wg-prior-adj]")?.value || 0);
                            const priorDed = Number(gRow.querySelector("[data-wg-prior-deduct]")?.value || 0);
                            const priorTx = gRow.querySelector("[data-wg-prior-tx]")?.value || "";
                            const note = gRow.querySelector("[data-wg-note]")?.value || "";

                            if (wrongQty > 0 && (gQty <= 0 || gGood + gDam !== gQty || gRef < 0 || gRef > gQty)) {
                                cardValid = false;
                                errors.push("Nhóm hàng giao nhầm chưa hợp lệ hoặc tổng Đạt/Hỏng không khớp.");
                            }
                            if (wrongQty > 0 && mode === "APPLY" && (!apid || !abid || !obid)) {
                                cardValid = false;
                                errors.push("Để áp dụng điều chỉnh kho ngay, chọn đủ SP thực giao, lô thực giao và lô gốc.");
                            }
                            if (apid && abid && obid && Number(apid) === Number(card.dataset.pid) && Number(abid) === Number(obid)) {
                                cardValid = false;
                                errors.push("Lô thực giao không được trùng với lô gốc.");
                            }
                            allocSum += gQty;
                            wrongRefund += gRef;
                            wrongInelig += gQty - gRef;
                            groups.push({
                                actual_product_id: apid,
                                actual_batch_id: abid,
                                qty: gQty,
                                good_qty: gGood,
                                damaged_qty: gDam,
                                refund_qty: gRef,
                                orig_batch_id: obid,
                                reconcile_mode: mode,
                                prior_adj_qty: priorAdj,
                                prior_deduct_qty: priorDed,
                                prior_tx_id: priorTx,
                                prior_actual_tx_id: gRow.querySelector("[data-wg-prior-actual-tx]")?.value || "",
                                note,
                            });
                        });
                    }
                    if (wrongQty > 0 && allocSum !== wrongQty) {
                        cardValid = false;
                        errors.push(`Đã phân bổ ${allocSum}/${wrongQty} sản phẩm giao nhầm.`);
                    }
                    if (allocEl) allocEl.textContent = String(allocSum);
                    if (targetEl) targetEl.textContent = String(wrongQty);
                    if (addBtn) addBtn.hidden = allocSum >= wrongQty || wrongQty === 0;
                    if (hiddenJson) hiddenJson.value = JSON.stringify(groups);

                    totalWrong += wrongQty;
                    totalInelig += wrongInelig;
                    cardRefundQty += wrongRefund;
                } else {
                    if (normalMode) normalMode.hidden = false;
                    if (wrongMode) wrongMode.hidden = true;
                    if (normalLots) normalLots.hidden = false;

                    const r = Number(restockInp?.value || 0);
                    const nr = Number(rnrInp?.value || 0);
                    const inel = Number(inelInp?.value || 0);
                    if (r + nr + inel !== rec || r < 0 || nr < 0 || inel < 0) {
                        cardValid = false;
                        errors.push(`Tổng 3 nhóm thực nhận của sản phẩm phải bằng ${rec}.`);
                    }
                    if (r > 0 && nonRestockCauses.has(effCause)) {
                        cardValid = false;
                        errors.push("Hàng lỗi/hết hạn/hư hỏng không được nhập lại kho bán.");
                    }
                    totalRestock += r;
                    totalRnr += nr;
                    totalInelig += inel;
                    cardRefundQty += r + nr;
                }

                const badge = card.querySelector("[data-item-sum-badge]");
                if (badge) {
                    badge.textContent = cardValid ? "Hợp lệ" : "Chưa khớp";
                    badge.classList.toggle("is-invalid", !cardValid);
                }
                if (!cardValid) valid = false;

                const cappedRefundQty = Math.min(approved, cardRefundQty);
                eligibleMoney += net(cappedRefundQty);
                ineligibleMoney += net(approved) - net(cappedRefundQty);
            });

            if (dispWrap && dispSelect) {
                dispWrap.hidden = totalInelig === 0;
                dispSelect.required = totalInelig > 0;
            }

            const finalAmt = Math.min(paidMax, Math.max(0, eligibleMoney - Number(form.dataset.deduction || 0)));
            if (elElig) elElig.textContent = fmt(Math.min(paidMax, eligibleMoney));
            if (elInelig) elInelig.textContent = valid ? fmt(ineligibleMoney) : "Chưa xác định";
            if (elFinal) elFinal.textContent = fmt(finalAmt);

            if (notePreview) {
                const parts = [`Đã nhận ${totalRec}/${totalApproved} sản phẩm`];
                const sub = [];
                if (totalRestock > 0) sub.push(`${totalRestock} sản phẩm giao đúng đủ điều kiện nhập kho và hoàn tiền`);
                if (totalRnr > 0) sub.push(`${totalRnr} sản phẩm giao đúng được hoàn tiền nhưng không nhập kho`);
                if (totalWrong > 0) sub.push(`${totalWrong} sản phẩm giao nhầm cần đối soát kho`);
                if (totalInelig > 0) sub.push(`${totalInelig} sản phẩm không đủ điều kiện hoàn tiền`);
                if (totalShortage > 0) sub.push(`${totalShortage} sản phẩm phòng khám giao thiếu`);
                if (totalMiss > 0) sub.push(`${totalMiss} sản phẩm khách chưa mang đến`);
                notePreview.textContent = `Ghi chú tự động: ${parts[0]}${sub.length ? ": " + sub.join("; ") : ""}.`;
            }

            if (errBox) {
                if (errors.length && actualCause?.value) {
                    errBox.hidden = false;
                    errBox.textContent = [...new Set(errors)].join(" ");
                } else {
                    errBox.hidden = true;
                    errBox.textContent = "";
                }
            }
            if (submitBtn) submitBtn.disabled = !valid;
        }

        form.addEventListener("input", (e) => {
            if (e.target !== confirmCheck && confirmCheck) confirmCheck.checked = false;
            updateInspection();
        });
        form.addEventListener("change", (e) => {
            if (e.target !== confirmCheck && confirmCheck) confirmCheck.checked = false;
            updateInspection();
        });
        updateInspection();
    }

    // 3. Return refund 3-second polling + manual refresh + copy + VietQR lookup
    function bindPanelInteractions(root) {
        if (!root) return;
        root.querySelectorAll("[data-refund-copy]").forEach((btn) => {
            btn.addEventListener("click", async () => {
                try {
                    await navigator.clipboard.writeText(btn.dataset.refundCopy);
                    btn.textContent = "Đã sao chép";
                } catch {
                    btn.textContent = "Không sao chép được";
                }
            });
        });

        const lookupBtn = root.querySelector("[data-refund-lookup]");
        if (lookupBtn) {
            const sf = lookupBtn.closest("form");
            const { bank, account, holder } = sf.elements;
            const msg = sf.querySelector("[data-lookup-status]");
            let rev = 0;
            [bank, account].forEach((el) => {
                if (!el) return;
                const clear = () => {
                    rev++;
                    if (holder) holder.value = "";
                    if (msg) msg.textContent = "Tra cứu lại hoặc nhập tên thủ công.";
                };
                el.addEventListener("input", clear);
                if (el === bank) el.addEventListener("change", clear);
            });
            lookupBtn.addEventListener("click", async () => {
                if (!bank?.value || !/^\d{6,24}$/.test(account?.value || "")) {
                    if (msg) msg.textContent = "Chọn ngân hàng và nhập số tài khoản hợp lệ.";
                    return;
                }
                const v = ++rev;
                lookupBtn.disabled = true;
                if (msg) msg.textContent = "Đang tra cứu…";
                try {
                    const r = await fetch(lookupBtn.dataset.url, {
                        method: "POST",
                        headers: {
                            "Content-Type": "application/json",
                            "X-CSRF-Token": sf.dataset.csrf || "",
                        },
                        body: JSON.stringify({ bank: bank.value, account: account.value }),
                    });
                    const j = await r.json();
                    if (v !== rev) return;
                    if (!r.ok) throw Error(j.error);
                    if (holder) holder.value = j.holder;
                    if (msg) msg.textContent = "Đã tra cứu tên. Kiểm tra lại trước khi lưu.";
                } catch (e) {
                    if (v === rev && msg) msg.textContent = e.message || "Không tra cứu được. Nhập tên thủ công.";
                } finally {
                    lookupBtn.disabled = false;
                }
            });
        }
    }

    let panel = document.getElementById("rsReturnRefundPanel");
    if (!panel) return;
    bindPanelInteractions(panel);
    if (panel.dataset.refundState !== "NEED_REFUND") return;

    let busy = false;
    let timer = null;

    async function checkStatus(manual = false) {
        if (busy || !panel || panel.dataset.refundState !== "NEED_REFUND") return;
        if (panel.dataset.refundMethod !== "BANK" && !manual) return;
        busy = true;
        const msg = panel.querySelector("[data-return-poll-message]");
        try {
            if (manual && panel.dataset.returnRefundSync) {
                const syncRes = await fetch(panel.dataset.returnRefundSync, {
                    method: "POST",
                    headers: {
                        "X-CSRF-Token": panel.dataset.csrf || "",
                        Accept: "application/json",
                    },
                });
                const syncData = await syncRes.json();
                if (!syncRes.ok && msg) {
                    msg.textContent = syncData.error || "Không kiểm tra được giao dịch.";
                }
            }

            const res = await fetch(panel.dataset.returnRefundStatus, {
                cache: "no-store",
                credentials: "same-origin",
                headers: { Accept: "application/json" },
                signal: AbortSignal.timeout(10000),
            });
            if (!res.ok) throw Error("status");
            const data = await res.json();
            if (
                data.status !== panel.dataset.refundState ||
                data.method !== panel.dataset.refundMethod ||
                String(Number(data.observed)) !== panel.dataset.refundObserved ||
                data.reference !== panel.dataset.refundReference
            ) {
                const tpl = document.createElement("template");
                tpl.innerHTML = data.html.trim();
                const next = tpl.content.firstElementChild;
                if (!next) {
                    panel.remove();
                    panel = null;
                    clearInterval(timer);
                    return;
                }
                panel.replaceWith(next);
                panel = next;
                bindPanelInteractions(panel);
                if (panel.dataset.refundState !== "NEED_REFUND") clearInterval(timer);
            } else if (msg && manual) {
                msg.textContent = "Chưa có giao dịch tiền ra mới khớp mã hoàn tiền.";
            }
        } catch {
            if (msg) msg.textContent = "Chưa kiểm tra được giao dịch. Hệ thống sẽ thử lại; không chuyển thêm nếu đã chuyển tiền.";
        } finally {
            busy = false;
        }
    }

    document.addEventListener("click", (e) => {
        if (e.target.closest("[data-return-refund-refresh]")) checkStatus(true);
    });
    document.addEventListener("visibilitychange", () => {
        if (!document.hidden) checkStatus(false);
    });
    timer = setInterval(() => {
        if (!document.hidden) checkStatus(false);
    }, 3000);
})();
