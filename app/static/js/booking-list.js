"use strict";

document.addEventListener("DOMContentLoaded", function () {

    const rows = document.querySelectorAll(
        ".vm-booking-clickable-row[data-appointment-url]"
    );

    rows.forEach(function (row) {

        row.addEventListener("click", function (event) {

            if (event.defaultPrevented) {
                return;
            }

            if (event.button !== 0) {
                return;
            }

            // Không can thiệp vào các liên kết hoặc
            // nút thao tác riêng nếu được bổ sung sau này.
            if (
                event.target.closest(
                    "a, button, input, select, textarea, label"
                )
            ) {
                return;
            }

            // Không điều hướng khi người dùng
            // đang bôi đen nội dung để sao chép.
            const selection = window.getSelection();

            if (
                selection &&
                selection.toString().trim()
            ) {
                return;
            }

            const url = row.dataset.appointmentUrl;

            if (!url) {
                return;
            }

            // Hỗ trợ Ctrl + Click hoặc Command + Click.
            if (event.ctrlKey || event.metaKey) {

                window.open(
                    url,
                    "_blank",
                    "noopener,noreferrer"
                );

                return;
            }

            window.location.assign(url);

        });

    });

});