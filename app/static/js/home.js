document.addEventListener(
    "DOMContentLoaded",
    () => {
        const carousel =
            document.querySelector(
                ".home-hero-visual"
            );

        const slides = [
            ...document.querySelectorAll(
                ".home-hero-slide"
            ),
        ];

        const dots = [
            ...document.querySelectorAll(
                ".home-hero-dots button"
            ),
        ];

        const previousButton =
            document.getElementById(
                "heroPrevious"
            );

        const nextButton =
            document.getElementById(
                "heroNext"
            );


        /* guard */

        if (slides.length === 0) {
            return;
        }


        let currentSlide = 0;
        let automaticTimer = null;

        const slideInterval = 5000;


        /* show slide */

        const showSlide = (index) => {
            currentSlide =
                (
                    index
                    + slides.length
                )
                % slides.length;


            slides.forEach(
                (slide, slideIndex) => {
                    const isActive =
                        slideIndex
                        === currentSlide;

                    slide.classList.toggle(
                        "is-active",
                        isActive
                    );

                    slide.setAttribute(
                        "aria-hidden",
                        isActive
                            ? "false"
                            : "true"
                    );
                }
            );


            dots.forEach(
                (dot, dotIndex) => {
                    const isActive =
                        dotIndex
                        === currentSlide;

                    dot.classList.toggle(
                        "is-active",
                        isActive
                    );

                    dot.setAttribute(
                        "aria-current",
                        isActive
                            ? "true"
                            : "false"
                    );
                }
            );
        };


        /* next / previous */

        const showNextSlide = () => {
            showSlide(
                currentSlide + 1
            );
        };


        const showPreviousSlide = () => {
            showSlide(
                currentSlide - 1
            );
        };


        /* auto play */

        const stopAutomaticSlide = () => {
            if (automaticTimer === null) {
                return;
            }

            window.clearInterval(
                automaticTimer
            );

            automaticTimer = null;
        };


        const startAutomaticSlide = () => {
            stopAutomaticSlide();

            if (slides.length <= 1) {
                return;
            }

            automaticTimer =
                window.setInterval(
                    showNextSlide,
                    slideInterval
                );
        };


        const restartAutomaticSlide = () => {
            stopAutomaticSlide();
            startAutomaticSlide();
        };


        /* arrow buttons */

        previousButton
            ?.addEventListener(
                "click",
                () => {
                    showPreviousSlide();
                    restartAutomaticSlide();
                }
            );


        nextButton
            ?.addEventListener(
                "click",
                () => {
                    showNextSlide();
                    restartAutomaticSlide();
                }
            );


        /* dots */

        dots.forEach(
            (dot, dotIndex) => {
                dot.addEventListener(
                    "click",
                    () => {
                        const target =
                            Number(
                                dot.dataset.slide
                            );

                        showSlide(
                            Number.isInteger(target)
                                ? target
                                : dotIndex
                        );

                        restartAutomaticSlide();
                    }
                );
            }
        );



        /* keyboard chỉ đổi slide khi focus đang ở carousel. không bắt arrowleft/right toàn trang. */

        carousel
            ?.addEventListener(
                "keydown",
                (event) => {
                    if (
                        event.key
                        === "ArrowLeft"
                    ) {
                        event.preventDefault();

                        showPreviousSlide();
                        restartAutomaticSlide();
                    }

                    if (
                        event.key
                        === "ArrowRight"
                    ) {
                        event.preventDefault();

                        showNextSlide();
                        restartAutomaticSlide();
                    }
                }
            );


        /* page visibility khi chuyển tab thì dừng carousel để tránh timer chạy ngầm. khi quay lại mới chạy tiếp. */

        document.addEventListener(
            "visibilitychange",
            () => {
                if (document.hidden) {
                    stopAutomaticSlide();
                } else {
                    restartAutomaticSlide();
                }
            }
        );


        /* initialize */

        showSlide(0);
        startAutomaticSlide();

        /* Slide-style scroll reveal cho các phần bên dưới */
        const registerReveal = (el, variant = "up", delayMs = 0) => {
            if (!el || el.classList.contains("vm-reveal")) return;
            el.classList.add("vm-reveal");
            if (variant !== "up") {
                el.dataset.reveal = variant;
            }
            if (delayMs > 0) {
                el.style.setProperty("--reveal-delay", `${delayMs}ms`);
            }
        };

        document.querySelectorAll(
            ".vm-voucher-section, .home-section-top, .home-process .home-section-heading"
        ).forEach((el) => registerReveal(el, "up", 0));

        document.querySelectorAll(
            ".home-service-grid, .home-doctor-grid, .home-shop-grid, .home-process-grid"
        ).forEach((grid) => {
            [...grid.children].forEach((child, idx) => {
                registerReveal(child, "up", Math.min(idx * 85, 340));
            });
        });

        registerReveal(document.querySelector(".home-benefits-card"), "left", 0);
        registerReveal(document.querySelector(".home-mascot-card"), "right", 120);
        registerReveal(document.querySelector(".home-cta-card"), "scale", 0);

        const revealTargets = [...document.querySelectorAll(".vm-reveal")];
        if (revealTargets.length > 0) {
            if (!("IntersectionObserver" in window)) {
                revealTargets.forEach((el) => el.classList.add("is-revealed"));
            } else {
                const observer = new IntersectionObserver(
                    (entries) => {
                        entries.forEach((entry) => {
                            if (entry.isIntersecting) {
                                entry.target.classList.add("is-revealed");
                                observer.unobserve(entry.target);
                            }
                        });
                    },
                    {
                        threshold: 0.12,
                        rootMargin: "0px 0px -36px 0px",
                    }
                );
                revealTargets.forEach((el) => observer.observe(el));
            }
        }
    }
);