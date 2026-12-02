/**
 * VetMate - Booking flash messages
 * Tự động đóng thông báo sau 7 giây.
 */

document.addEventListener("DOMContentLoaded", function () {

    const ALERT_DURATION = 7000;
    const FADE_DURATION = 300;

    const alerts = document.querySelectorAll(
        ".vm-booking-page .vm-create-alert"
    );

    alerts.forEach(function (alert) {

        let closing = false;
        let timer = null;

        function closeAlert() {

            if (closing) {
                return;
            }

            closing = true;

            window.clearTimeout(timer);

            alert.classList.add("is-dismissing");

            window.setTimeout(function () {
                alert.remove();
            }, FADE_DURATION);

        }

        const closeButton = alert.querySelector(
            ".vm-create-alert-close"
        );

        if (closeButton) {
            closeButton.addEventListener(
                "click",
                closeAlert
            );
        }

        timer = window.setTimeout(
            closeAlert,
            ALERT_DURATION
        );

    });

});