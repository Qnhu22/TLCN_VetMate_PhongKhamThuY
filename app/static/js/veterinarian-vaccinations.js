(() => {
    'use strict';
    const vaccine = document.getElementById('vaccineID');
    const day = document.getElementById('vaccinationDate');
    const mode = document.getElementById('nextDueMode');
    const next = document.getElementById('nextDueDate');
    const hint = document.getElementById('vaccination-date-hint');
    const preview = document.getElementById('vaccination-reminder-preview');
    if (!vaccine || !day || !mode || !next) return;
    const parse = value => {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
        const result = new Date(`${value}T00:00:00Z`);
        return Number.isFinite(result.getTime()) && result.toISOString().slice(0, 10) === value ? result : null;
    };
    const display = date => date.toISOString().slice(0, 10).split('-').reverse().join('/');
    function update() {
        const interval = Number(vaccine.selectedOptions[0]?.dataset.intervalDays);
        const start = parse(day.value);
        next.readOnly = mode.value !== 'MANUAL';
        if (mode.value === 'NONE') {
            next.value = '';
            hint.textContent = 'Không tạo nhắc tiêm cho bản ghi này.';
        } else if (mode.value === 'AUTO') {
            next.value = '';
            hint.textContent = 'Vaccine chưa có khoảng cách tiêm. Chọn ngày thủ công nếu cần nhắc tiêm.';
            if (Number.isInteger(interval) && interval > 0 && start) {
                start.setUTCDate(start.getUTCDate() + interval);
                if (Number.isFinite(start.getTime()) && start.getUTCFullYear() <= 9998) {
                    next.value = start.toISOString().slice(0, 10);
                    hint.textContent = `Khoảng cách gợi ý: ${interval} ngày. Bác sĩ kiểm tra trước khi lưu.`;
                } else hint.textContent = 'Khoảng cách tiêm vượt giới hạn ngày. Chọn ngày thủ công.';
            }
        } else hint.textContent = 'Ngày do bác sĩ xác định cho lần tiêm tiếp theo.';
        preview.textContent = '';
        const due = parse(next.value);
        if (due) {
            const early = new Date(due);
            early.setUTCDate(early.getUTCDate() - 7);
            preview.textContent = `Mốc nhắc chủ nuôi: ${display(early)} và ${display(due)}. Nhắc được xử lý sau khi ca khám hoàn tất; không tự đặt lịch.`;
        }
    }
    [vaccine, day, mode, next].forEach(input => input.addEventListener('change', update));
    update();
})();
