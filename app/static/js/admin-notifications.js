document.addEventListener("DOMContentLoaded", () => {
    const root = document.getElementById("adminNotifRoot");
    if (!root) {
        return;
    }

    const bell = document.getElementById("adminNotifBell");
    const panel = document.getElementById("adminNotifPanel");
    const badge = root.querySelector("[data-admin-badge]");
    const pill = root.querySelector("[data-admin-pill]");
    const markAllBtn = root.querySelector("[data-admin-all]");
    const listEl = root.querySelector("[data-admin-items]");
    const emptyEl = root.querySelector("[data-admin-empty]");
    const messageEl = root.querySelector("[data-admin-message]");

    const exactDateFmt = new Intl.DateTimeFormat("vi-VN", {
        dateStyle: "short",
        timeStyle: "short",
        timeZone: "Asia/Ho_Chi_Minh",
    });

    let csrf = "";
    let busy = false;

    const formatRelativeTime = (isoText) => {
        const created = new Date(isoText);
        if (Number.isNaN(created.getTime())) {
            return "";
        }
        const diffSec = Math.max(0, Math.floor((Date.now() - created.getTime()) / 1000));
        if (diffSec < 60) {
            return "Vừa xong";
        }
        const diffMin = Math.floor(diffSec / 60);
        if (diffMin < 60) {
            return `${diffMin} phút trước`;
        }
        const diffHour = Math.floor(diffMin / 60);
        if (diffHour < 24) {
            return `${diffHour} giờ trước`;
        }
        const diffDay = Math.floor(diffHour / 24);
        if (diffDay < 7) {
            return `${diffDay} ngày trước`;
        }
        return exactDateFmt.format(created);
    };

    const iconSpec = (type) => {
        if (type === "ADMIN_STATUS_CHANGE") {
            return {
                tone: "is-amber",
                svg: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"></path><path d="M12 8v4"></path><path d="M12 16h.01"></path></svg>',
            };
        }
        if (type === "ADMIN_ROLE_CHANGE" || type === "ADMIN_ACCOUNT_VERIFIED") {
            return {
                tone: "is-teal",
                svg: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"></path><path d="m9 12 2 2 4-4"></path></svg>',
            };
        }
        return {
            tone: "is-pink",
            svg: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"></path><circle cx="9" cy="7" r="4"></circle><line x1="19" y1="8" x2="19" y2="14"></line><line x1="22" y1="11" x2="16" y2="11"></line></svg>',
        };
    };

    const closePanel = () => {
        panel.hidden = true;
        bell.setAttribute("aria-expanded", "false");
    };

    const openPanel = () => {
        panel.hidden = false;
        bell.setAttribute("aria-expanded", "true");
        loadNotifications();
    };

    const updateUnreadUI = (unread) => {
        const count = Number(unread) || 0;
        badge.hidden = count <= 0;
        badge.textContent = count > 99 ? "99+" : String(count);
        pill.hidden = count <= 0;
        pill.textContent = count > 99 ? "99+ mới" : `${count} mới`;
        markAllBtn.disabled = count <= 0;
    };

    const renderItems = (items) => {
        listEl.replaceChildren();
        messageEl.hidden = true;
        messageEl.textContent = "";

        if (!items || items.length === 0) {
            emptyEl.hidden = false;
            return;
        }
        emptyEl.hidden = true;

        for (const n of items) {
            const btn = document.createElement("button");
            btn.type = "button";
            btn.className = "admin-notif-item" + (n.read ? "" : " is-unread");

            const spec = iconSpec(n.type);
            const iconBox = document.createElement("span");
            iconBox.className = `admin-notif-icon ${spec.tone}`;
            iconBox.innerHTML = spec.svg;

            const content = document.createElement("span");
            content.className = "admin-notif-content";

            const title = document.createElement("span");
            title.className = "admin-notif-item-title";
            title.textContent = n.title || "";

            const desc = document.createElement("p");
            desc.className = "admin-notif-item-desc";
            desc.textContent = n.content || "";

            const time = document.createElement("time");
            time.className = "admin-notif-item-time";
            time.dateTime = n.created || "";
            time.textContent = formatRelativeTime(n.created);
            const dt = new Date(n.created);
            if (!Number.isNaN(dt.getTime())) {
                time.title = exactDateFmt.format(dt);
            }

            content.append(title, desc, time);
            btn.append(iconBox, content);

            if (!n.read) {
                const dot = document.createElement("span");
                dot.className = "admin-notif-unread-dot";
                dot.setAttribute("aria-hidden", "true");
                btn.append(dot);
            }

            btn.addEventListener("click", () => {
                markAsRead({ id: n.id }, n.url);
            });

            listEl.append(btn);
        }
    };

    const loadNotifications = async () => {
        if (busy) {
            return;
        }
        busy = true;
        try {
            const url = new URL(root.dataset.url, window.location.origin);
            url.searchParams.set("page", "1");
            const res = await fetch(url, {
                cache: "no-store",
                credentials: "same-origin",
            });
            if (!res.ok) {
                throw new Error("Không tải được thông báo quản trị.");
            }
            const data = await res.json();
            csrf = data.csrf || "";
            updateUnreadUI(data.unread);
            renderItems(data.items || []);
        } catch (err) {
            listEl.replaceChildren();
            emptyEl.hidden = true;
            updateUnreadUI(0);
            messageEl.textContent = err.message || "Không tải được thông báo quản trị.";
            messageEl.hidden = false;
        } finally {
            busy = false;
        }
    };

    const markAsRead = async (payload, targetUrl) => {
        if (busy) {
            return;
        }
        busy = true;
        try {
            const res = await fetch(root.dataset.read, {
                method: "POST",
                credentials: "same-origin",
                headers: {
                    "Content-Type": "application/json",
                    "X-CSRF-Token": csrf,
                },
                body: JSON.stringify(payload),
            });
            if (!res.ok) {
                throw new Error("Không cập nhật được trạng thái thông báo.");
            }
            if (targetUrl) {
                window.location.assign(targetUrl);
                return;
            }
        } catch (err) {
            messageEl.textContent = err.message || "Không cập nhật được trạng thái thông báo.";
            messageEl.hidden = false;
            return;
        } finally {
            busy = false;
        }
        await loadNotifications();
    };

    bell.addEventListener("click", (event) => {
        event.stopPropagation();
        if (panel.hidden) {
            openPanel();
        } else {
            closePanel();
        }
    });

    markAllBtn.addEventListener("click", () => {
        markAsRead({ all: true });
    });

    document.addEventListener("click", (event) => {
        if (!root.contains(event.target)) {
            closePanel();
        }
    });

    document.addEventListener("keydown", (event) => {
        if (event.key === "Escape" && !panel.hidden) {
            closePanel();
        }
    });

    loadNotifications();
    window.setInterval(() => {
        if (!document.hidden && panel.hidden) {
            loadNotifications();
        }
    }, 30000);
    document.addEventListener("visibilitychange", () => {
        if (!document.hidden) {
            loadNotifications();
        }
    });
});
