(() => {
    "use strict";
    const root = document.querySelector("[data-address-root]");
    if (!root) return;
    const q = (s) => root.querySelector(s);
    const cart = root.hasAttribute("data-cart-delivery");
    const checkout = root.hasAttribute("data-checkout");
    const key = "vetmate-delivery-v1";
    let state = { method: "PICKUP", addressID: null, paymentMethod: "COD" };
    try {
        Object.assign(state, JSON.parse(sessionStorage.getItem(key) || "{}"));
    } catch {}
    if (!["PICKUP", "DELIVERY"].includes(state.method)) state.method = "PICKUP";
    if (!["COD", "SEPAY"].includes(state.paymentMethod)) state.paymentMethod = "COD";
    const save = () => sessionStorage.setItem(key, JSON.stringify(state));

    const node = (tag, t, cls) => {
        const n = document.createElement(tag);
        n.textContent = t || "";
        if (cls) n.className = cls;
        return n;
    };

    async function api(url, data) {
        const r = await fetch(url, {
            cache: "no-store",
            ...(data
                ? {
                      method: "POST",
                      headers: {
                          "Content-Type": "application/json",
                          "X-CSRF-Token": root.dataset.csrf,
                      },
                      body: JSON.stringify(data),
                  }
                : {}),
        });
        let j;
        try {
            j = await r.json();
        } catch {
            throw Error("Không thể kết nối. Vui lòng tải lại trang.");
        }
        if (!r.ok) throw Error(j.error || "Thao tác không thành công.");
        return j;
    }

    const button = (t, fn, cls = "shop-outline") => {
        const b = node("button", t, cls);
        b.type = "button";
        b.onclick = fn;
        return b;
    };

    let addresses = [];
    let busy = false;
    let editing = null;
    const form = q("[data-address-form]");
    const dialog = q("dialog");
    const err = q("[data-address-error]");

    function render(initial = false) {
        if (cart && initial && !addresses.some((a) => a.addressID === state.addressID)) {
            state.addressID = addresses.find((a) => a.isDefault)?.addressID || null;
            save();
        }
        const list = q("[data-address-list]");
        list.replaceChildren();
        if (!addresses.length) list.append(node("p", "Chưa có địa chỉ nhận hàng."));
        for (const a of addresses) {
            const card = node("article", "", "vm-address-card");
            const head = node("div", "", "vm-address-head");
            const actions = node("div", "", "vm-address-actions");
            if (cart) {
                const radio = node("input");
                radio.type = "radio";
                radio.name = "address";
                radio.checked = a.addressID === state.addressID;
                radio.setAttribute("aria-label", "Chọn " + a.addressLine);
                radio.onchange = () => {
                    state.addressID = a.addressID;
                    save();
                };
                head.append(radio);
            }
            head.append(node("strong", a.recipientName + " · " + a.phone));
            const star = button(
                a.isDefault ? "★" : "☆",
                () => mutate({ action: "default", addressID: a.addressID, isDefault: !a.isDefault }),
                "vm-address-star"
            );
            star.title = a.isDefault ? "Bỏ mặc định" : "Đặt mặc định";
            star.setAttribute("aria-label", star.title);
            star.setAttribute("aria-pressed", String(a.isDefault));
            head.append(star);
            const addrParts = [a.addressLine, a.ward, a.ghnDistrictName, a.province].filter(Boolean);
            card.append(head, node("p", addrParts.join(", ")));
            if (a.isDefault) card.append(node("small", "Địa chỉ mặc định"));
            actions.append(
                button("Sửa", () => edit(a)),
                button("Xóa", () => {
                    if (confirm("Xóa địa chỉ này?")) mutate({ action: "delete", addressID: a.addressID });
                })
            );
            card.append(actions);
            list.append(card);
        }
    }

    async function mutate(data) {
        if (busy) return;
        busy = true;
        err.textContent = "";
        try {
            addresses = (await api(root.dataset.api, data)).addresses;
            if (data.action === "delete" && state.addressID === data.addressID) {
                state.addressID = null;
                save();
            }
            if (dialog.open) dialog.close();
            render();
        } catch (e) {
            err.textContent = e.message;
            if (dialog.open) form.querySelector("[data-form-error]").textContent = e.message;
        } finally {
            busy = false;
        }
    }

    let provinces = [];
    let wards = [];
    let wardRequest = 0;
    const formError = () => form.querySelector("[data-form-error]");
    function options(select, rows, key, placeholder) {
        select.replaceChildren(new Option(placeholder, ""), ...rows.map(r => new Option(r.name, String(r[key]))));
    }
    async function loadProvinces() {
        const res = await api("/shop/ghn/provinces");
        provinces = res.provinces || [];
        if (!provinces.length) throw Error("Chưa tải được danh mục GHN. Vui lòng thử lại.");
        options(form.elements.province, provinces, "id", "Chọn tỉnh / thành phố");
    }
    async function loadWards(pid, selected = "") {
        const requestId = ++wardRequest;
        const select = form.elements.ward;
        wards = [];
        select.disabled = true;
        options(select, [], "code", pid ? "Đang tải…" : "Chọn phường / xã");
        if (!pid) return;
        try {
            const res = await api(`/shop/ghn/wards?province_id=${encodeURIComponent(pid)}`);
            if (requestId !== wardRequest) return;
            wards = res.wards || [];
            options(select, wards, "code", "Chọn phường / xã");
            select.value = selected;
            select.disabled = !wards.length;
            if (!wards.length) throw Error("Không có danh mục phường / xã. Vui lòng thử lại.");
        } catch (e) {
            if (requestId === wardRequest) { options(select, [], "code", "Không tải được phường / xã"); formError().textContent = e.message; }
        }
    }
    async function edit(a) {
        editing = a?.addressID || null;
        form.reset();
        ++wardRequest;
        formError().textContent = "";
        for (const k of ["recipientName", "phone", "addressLine"]) form.elements[k].value = a?.[k] || "";
        form.elements.isDefault.checked = !!a?.isDefault;
        options(form.elements.province, [], "id", "Đang tải…");
        options(form.elements.ward, [], "code", "Chọn phường / xã");
        form.elements.ward.disabled = true;
        dialog.showModal();
        try {
            await loadProvinces();
            if (a && !a.ghnDistrictId && provinces.some(p => String(p.id) === String(a.ghnProvinceId))) {
                form.elements.province.value = String(a.ghnProvinceId);
                await loadWards(a.ghnProvinceId, String(a.ghnWardCode || ""));
            } else if (a) {
                formError().textContent = "Vui lòng chọn lại tỉnh/thành và phường/xã theo danh mục hiện tại.";
            }
        } catch (e) { formError().textContent = e.message; }
    }
    if (form) {
        form.prepend(node("p", "", "vm-form-error"));
        form.firstChild.setAttribute("data-form-error", "");
        q("[data-address-add]").onclick = () => edit(null);
        q("[data-address-cancel]").onclick = () => dialog.close();
        form.elements.province.onchange = () => {
            formError().textContent = "";
            loadWards(form.elements.province.value);
        };
        form.onsubmit = (e) => {
            e.preventDefault();
            const p = provinces.find(p => String(p.id) === form.elements.province.value);
            const w = wards.find(w => String(w.code) === form.elements.ward.value);
            if (!p || !w || form.elements.ward.disabled) { formError().textContent = "Vui lòng chọn đầy đủ địa chỉ GHN."; return; }
            mutate({ ...Object.fromEntries(new FormData(form)), province:p.name, ward:w.name,
                ghnProvinceId:p.id, ghnWardCode:w.code, isDefault:form.elements.isDefault.checked,
                action:editing ? "edit" : "add", addressID:editing });
        };

        api(root.dataset.api)
            .then((r) => {
                addresses = r.addresses;
                render(true);
            })
            .catch((e) => (err.textContent = e.message));
    }

    if (cart) {
        const refresh = () => {
            q("[data-delivery]").hidden = state.method !== "DELIVERY";
            q("[data-fee]").textContent = state.method === "DELIVERY" ? "Tính ở bước tiếp theo" : "0 ₫";
            save();
            document.dispatchEvent(new Event("vm-delivery-change"));
        };
        root.querySelectorAll("[name=method]").forEach((n) => {
            n.checked = n.value === state.method;
            n.onchange = () => {
                state.method = n.value;
                refresh();
            };
        });
        refresh();
        return;
    }

    if (!checkout) return;

    const paymentOptionsWrap = q("[data-payment-options]");
    const paymentLabel = () => {
        if (state.method !== "DELIVERY") return "Thanh toán tại phòng khám";
        return state.paymentMethod === "SEPAY"
            ? "Chuyển khoản QR Ngân hàng (SePay - 15 phút)"
            : "Thanh toán khi nhận hàng (COD)";
    };

    if (paymentOptionsWrap) {
        paymentOptionsWrap.hidden = state.method !== "DELIVERY";
        paymentOptionsWrap.querySelectorAll('input[name="paymentMethod"]').forEach((r) => {
            r.checked = r.value === state.paymentMethod;
            r.onchange = () => {
                state.paymentMethod = r.value;
                save();
                q("[data-payment]").textContent = paymentLabel();
                preview().catch((e) => (error.textContent = e.message));
            };
        });
    }

    q("[data-payment]").textContent = paymentLabel();
    q("[data-delivery-summary]").textContent =
        state.method === "DELIVERY" ? "Giao tận nơi" : "Nhận tại phòng khám";

    let reviewed = null;
    let voucherQuote = null, previewSequence = 0;
    const voucherSelects = [q("[data-product-voucher]"), q("[data-shipping-voucher]")];
    const manual = [undefined, undefined];
    const selectedVoucher = (el) => voucherQuote?.vouchers.find(v => v.id === el.value && v.status === "AVAILABLE");
    const choose = (index, value) => { manual[index] = value; voucherSelects[index].value = value; updateVoucherPreview(); q(`[data-vc-list="${index}"]`).closest("details").open = false; };
    const formatVnd = n => new Intl.NumberFormat("vi-VN").format(n) + " ₫";
    function renderVoucherCards() {
        voucherSelects.forEach((el,index)=>{
            const list=q(`[data-vc-list="${index}"]`);
            list.replaceChildren();
            const clear=node("button","Không sử dụng","vm-vc-none"); clear.type="button";
            clear.onclick=()=>choose(index, ""); list.append(clear);
            const vouchers=voucherQuote.vouchers.filter(v=>v.bucket===(index?"SHIPPING":"PRODUCT"));
            if(!vouchers.length) list.append(node("small","Bạn chưa thu thập voucher loại này."));
            vouchers.sort((a,b)=>Number(b.status==="AVAILABLE")-Number(a.status==="AVAILABLE"));
            for(const v of vouchers){
                const b=node("button","","vm-vc-choice"); b.type="button"; b.disabled=v.status!=="AVAILABLE";
                b.setAttribute("aria-pressed",String(el.value===v.id));
                const icon=node("span","","vm-vc-icon"); icon.append(node("i","",index?"bi bi-truck":"bi bi-gift"));
                const copy=node("span","","vm-vc-copy"); copy.append(node("strong",v.name),node("small",v.code+" · Đơn từ "+formatVnd(v.minimum)),node("small","HSD: "+v.expiry),node("small",v.status==="AVAILABLE"?"Giảm "+formatVnd(v.discount):v.reason));
                b.append(icon,copy,node("span",el.value===v.id?"Đã chọn":b.disabled?"Không khả dụng":"Chọn","vm-vc-action"));
                b.onclick=()=>choose(index, v.id); list.append(b);
            }
        });
    }
    function updateVoucherPreview() {
        if (!voucherQuote) return;
        const amounts = voucherSelects.map(el => Number(selectedVoucher(el)?.discount || 0));
        const discount = amounts[0] + amounts[1];
        voucherSelects.forEach((el,i)=>{
            const v = selectedVoucher(el);
            q(`[data-vc-summary="${i}"]`).textContent = v ? v.code + " · Giảm " + formatVnd(v.discount) : "Không sử dụng";
            q(`[data-vc-amount="${i}"]`).textContent = "−" + formatVnd(amounts[i]);
            q(`[data-vc-row="${i}"]`).hidden = !amounts[i];
        });
        q("[data-vc-shipping]").hidden = state.method !== "DELIVERY";
        q("[data-voucher-discount-row]").hidden = !discount;
        q("[data-voucher-discount]").textContent = "−" + formatVnd(discount);
        q("[data-grand]").textContent = voucherQuote.grossAmount == null ? "Chưa tính được phí GHN" : discount ? formatVnd(voucherQuote.grossAmount - discount) : voucherQuote.total;
        q("[data-voucher-message]").textContent = discount ? "Bạn tiết kiệm " + formatVnd(discount) + ". Voucher sẽ được kiểm tra lại khi đặt hàng." : "Chỉ áp dụng tại VetMate Shop.";
        q("[data-next]").disabled = !voucherQuote.token || (voucherQuote.grossAmount - discount <= 0);
        renderVoucherCards();
    }
    voucherSelects.forEach((el,i) => el.addEventListener("change", () => choose(i,el.value)));
    async function preview() {
        reviewed = null;
        const seq = ++previewSequence;
        voucherQuote = null;
        voucherSelects.forEach((el,i) => {el.disabled = true; q(`[data-vc-list="${i}"]`).replaceChildren(node("small","Đang kiểm tra voucher…"));});
        q("[data-next]").disabled = true;
        q("[data-voucher-discount-row]").hidden = true;
        root.querySelectorAll("[data-vc-row]").forEach(el=>el.hidden=true);
        q("[data-fee]").textContent = "Đang tính…";
        q("[data-grand]").textContent = "Chưa kiểm tra";
        const ids = JSON.parse(sessionStorage.getItem("vetmate-checkout-selection-v1") || "[]");
        const r = await api(root.dataset.preview, {
            ids,
            method: state.method,
            addressID: state.addressID,
            paymentMethod: state.method === "DELIVERY" ? state.paymentMethod : "AT_CLINIC",
        }).catch(e => { if(seq===previewSequence){q("[data-fee]").textContent = "Chưa tính được"; q("[data-next]").disabled=false; voucherSelects.forEach((el,i)=>q(`[data-vc-list="${i}"]`).replaceChildren(node("small","Không tải được voucher. Vui lòng kiểm tra lại đơn hàng.")));} throw e; });
        if (seq !== previewSequence) throw new Error("Thông tin đã thay đổi, vui lòng kiểm tra lại.");
        voucherQuote = r;
        voucherSelects.forEach((el, index) => {

            el.replaceChildren(new Option("Không sử dụng", ""));
            for (const v of r.vouchers.filter(v => v.bucket === (index ? "SHIPPING" : "PRODUCT"))) {
                const opt = new Option(v.code + " · " + v.name + " · " + (v.status === "AVAILABLE" ? "−" + formatVnd(v.discount) : v.reason), v.id);
                opt.disabled = v.status !== "AVAILABLE";
                el.add(opt);
            }
            const candidates = r.vouchers.filter(v => v.bucket === (index ? "SHIPPING" : "PRODUCT") && v.status === "AVAILABLE").sort((a,b)=>Number(b.discount)-Number(a.discount)||a.code.localeCompare(b.code));
            if (manual[index] !== undefined && (manual[index] === "" || candidates.some(v=>v.id===manual[index]))) el.value = manual[index];
            else { manual[index] = undefined; el.value = candidates[0]?.id || ""; }
            el.disabled = false;
        });
        reviewed = {
            ids,
            method: state.method,
            addressID: state.addressID,
            paymentMethod: r.payment,
            token: r.token,
        };
        q("[data-grand]").textContent = r.total;
        q("[data-fee]").textContent = r.fee ?? "Chưa tính được";
        error.textContent = r.token ? "" : (r.shippingError || "Chưa tính được phí GHN. Kiểm tra địa chỉ hoặc tải lại trang.");
        updateVoucherPreview();
        const summary = r.address
            ? [
                  r.address.recipientName,
                  r.address.phone,
                  r.address.addressLine,
                  r.address.ward,
                  r.address.ghnDistrictName,
                  r.address.province,
              ]
                  .filter(Boolean)
                  .join(" · ")
            : "Nhận tại phòng khám";
        q("[data-delivery-summary]").textContent = summary;
        q("[data-review]").textContent = summary + " — " + paymentLabel();
        q("[data-review-items]").replaceChildren(
            ...r.items.map((i) => {
                const line = node("div", "", "vm-order-line");
                line.append(node("span", i.name + " × " + i.quantity), node("strong", i.subtotal));
                return line;
            }),
            node("strong", "Tổng dự kiến: " + q("[data-grand]").textContent)
        );
    }

    function show(s) {
        root.querySelectorAll("[data-stage]").forEach((n) => (n.hidden = Number(n.dataset.stage) !== s));
        root.querySelectorAll(".vm-checkout-progress li").forEach((n, i) => {
            n.classList.toggle("done", i < s);
            if (i === s) n.setAttribute("aria-current", "step");
            else n.removeAttribute("aria-current");
        });
    }

    const error = q("[data-checkout-error]");
    q("[data-next]").onclick = async () => {
        if (busy) return;
        busy = true;
        error.textContent = "";
        try {
            await preview();
            if (reviewed?.token && !q("[data-next]").disabled) show(2);
        } catch (e) {
            error.textContent = e.message;
        } finally {
            busy = false;
        }
    };
    q("[data-back]").onclick = () => show(1);
    const place = q("[data-place-order]");
    place.onclick = async () => {
        if (busy || !reviewed?.token) return;
        busy = true;
        place.disabled = true;
        error.textContent = "";
        try {
            let pending;
            try {
                pending = JSON.parse(sessionStorage.getItem("vm-order-request") || "null");
            } catch {}
            const signature = JSON.stringify([reviewed,...voucherSelects.map(el=>el.value)]);
            if (!pending || pending.signature !== signature) {
                pending = { signature, key: crypto.randomUUID() };
                sessionStorage.setItem("vm-order-request", JSON.stringify(pending));
            }
            const keyVal = pending.key;
            const r = await api(root.dataset.place, { ...reviewed, productVoucher: voucherSelects[0].value, shippingVoucher: voucherSelects[1].value, key: keyVal });
            sessionStorage.removeItem("vm-order-request");
            sessionStorage.removeItem("vetmate-checkout-selection-v1");
            location.assign(r.url);
        } catch (e) {
            error.textContent = e.message;
        } finally {
            busy = false;
            place.disabled = false;
        }
    };
    if (state.method === "DELIVERY") {
        api(root.dataset.api).then(r => {
            const a = r.addresses.find(a => String(a.addressID) === String(state.addressID));
            if (a) q("[data-delivery-summary]").textContent = [a.recipientName,a.phone,a.addressLine,a.ward,a.ghnDistrictName,a.province].filter(Boolean).join(" · ");
        }).catch(() => {});
    }
    preview().catch((e) => (error.textContent = e.message));
})();
