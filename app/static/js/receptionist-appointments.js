(() => {
    "use strict";

    const table = document.querySelector(
        ".receptionist-appointment-table"
    );

    if (!table) return;

    table.addEventListener("click", (event) => {
        const row = event.target.closest(
            "tr[data-appointment-url]"
        );

        if (!row || !table.contains(row)) return;

        // Không can thiệp vào các nút hoặc liên kết.
        if (
            event.target.closest(
                "a, button, input, select, textarea, label"
            )
        ) {
            return;
        }

        // Không chuyển trang khi đang bôi đen văn bản.
        if (window.getSelection()?.toString()) {
            return;
        }

        if (event.defaultPrevented || event.button !== 0) {
            return;
        }

        const url = row.dataset.appointmentUrl;

        if (!url) return;

        // Hỗ trợ mở lịch hẹn trong tab mới.
        if (event.ctrlKey || event.metaKey) {
            window.open(url, "_blank", "noopener");
            return;
        }

        window.location.assign(url);
    });
})();