document.addEventListener('DOMContentLoaded', () => {
    // Theme switching uses the shared dashboard.js, as in other roles.
    const managerRail = document.querySelector('.manager-rail');
    if (managerRail) {
        const collapse = document.getElementById('sidebarToggle');
        const open = document.getElementById('sidebarOpen');
        const syncSidebar = () => {
            const mobile = window.innerWidth <= 1024;
            const expanded = !document.body.classList.contains('sidebar-collapsed');
            const drawerOpen = managerRail.classList.contains('is-open');
            collapse?.setAttribute('aria-expanded', String(expanded));
            collapse?.setAttribute('aria-label', expanded ? 'Thu gọn thanh điều hướng' : 'Mở rộng thanh điều hướng');
            collapse?.setAttribute('title', expanded ? 'Thu gọn thanh điều hướng' : 'Mở rộng thanh điều hướng');
            open?.setAttribute('aria-expanded', String(drawerOpen));
            managerRail.inert = mobile && !drawerOpen;
        };
        // dashboard.js registers the state changes before these ARIA updates.
        for (const id of ['sidebarToggle', 'sidebarOpen', 'sidebarClose', 'dashboardOverlay']) {
            document.getElementById(id)?.addEventListener('click', syncSidebar);
        }
        document.addEventListener('keydown', event => {
            if (event.key === 'Escape') syncSidebar();
        });
        window.addEventListener('resize', syncSidebar);
        syncSidebar();
    }
    const staffType = document.getElementById('managerStaffType');
    const doctorFields = document.getElementById('managerDoctorFields');
    if (staffType && doctorFields) {
        const updateDoctorFields = () => {
            const isDoctor = staffType.value === 'VETERINARIAN';
            doctorFields.hidden = !isDoctor;
            doctorFields.disabled = !isDoctor;
        };
        staffType.addEventListener('change', updateDoctorFields);
        updateDoctorFields();
    }
    const medicine = document.getElementById('inventoryIsMedicine');
    const fields = document.getElementById('inventoryMedicineFields');
    if (medicine && fields) {
        const updateMedicine = () => {
            fields.hidden = !medicine.checked;
            fields.disabled = !medicine.checked;
        };
        medicine.addEventListener('change', updateMedicine);
        updateMedicine();
    }
    const stockRows = document.querySelector('[data-stock-rows]');
    const addStockRow = document.querySelector('[data-stock-add]');
    if (stockRows && addStockRow) {
        const updateRows = () => {
            const rows = stockRows.querySelectorAll('[data-stock-row]');
            addStockRow.disabled = rows.length >= 50;
            rows.forEach(row => { row.querySelector('[data-stock-remove]').disabled = rows.length === 1; });
        };
        addStockRow.addEventListener('click', () => {
            if (stockRows.children.length >= 50) return;
            const row = stockRows.firstElementChild.cloneNode(true);
            row.querySelectorAll('input, select').forEach(input => {
                input.value = '';
                if (input.tagName === 'SELECT') input.selectedIndex = 0;
            });
            stockRows.appendChild(row);
            updateRows();
            row.querySelector('input, select')?.focus();
        });
        stockRows.addEventListener('click', event => {
            const button = event.target.closest('[data-stock-remove]');
            if (!button || stockRows.children.length <= 1) return;
            button.closest('[data-stock-row]').remove();
            updateRows();
        });
        updateRows();
    }
});
