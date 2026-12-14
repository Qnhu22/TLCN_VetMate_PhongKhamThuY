// Refresh only the receptionist appointment list; preserve filters in the URL.
document.addEventListener("DOMContentLoaded", () => {
    if (!document.querySelector(".receptionist-appointments-page")) return;
    const form = document.querySelector(".receptionist-appointment-filters");
    let dirty = false;
    form?.addEventListener("input", () => { dirty = true; });
    form?.addEventListener("change", () => { dirty = true; });
    setInterval(() => {
        if (!dirty && !document.hidden && !form?.contains(document.activeElement)) location.reload();
    }, 30000);
});
