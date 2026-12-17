(() => {
    'use strict';
    const vaccine = document.getElementById('vaccineID');
    const day = document.getElementById('vaccinationDate');
    const mode = document.getElementById('nextDueMode');
    const next = document.getElementById('nextDueDate');
    const hint = document.getElementById('vaccination-date-hint');
    const preview = document.getElementById('vaccination-reminder-preview');
    const course = document.getElementById('courseID');
    const dose = document.getElementById('doseNumber');
    const plans = JSON.parse(document.getElementById('vaccination-plans')?.textContent || '{}');
    const courses = JSON.parse(document.getElementById('vaccination-courses')?.textContent || '[]');
    if (!vaccine || !day || !mode || !next) return;
    const parse = value => {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
        const result = new Date(`${value}T00:00:00Z`);
        return Number.isFinite(result.getTime()) && result.toISOString().slice(0, 10) === value ? result : null;
    };
    const display = date => date.toISOString().slice(0, 10).split('-').reverse().join('/');
    function update() {
        const selected = courses.find(c => String(c.id) === course?.value);
        if (selected) { vaccine.value = String(selected.vaccineID); dose.value = String(selected.number); }
        if (dose) dose.readOnly = Boolean(selected);
        const plan = selected?.plan || plans[vaccine.value];
        const number = Number(dose?.value || 1);
        const interval = plan ? Number(number < plan.primaryDoseCount ? plan.primaryIntervals[number - 1] : plan.boosterIntervalDays) : 0;
        const courseHint = document.getElementById('vaccination-course-hint');
        if (courseHint) courseHint.textContent = plan ? `${plan.primaryDoseCount} mũi cơ bản; khoảng cách: ${plan.primaryIntervals.join(', ') || 'không có'} ngày. Nhắc lại: ${plan.boosterIntervalDays ? plan.boosterIntervalDays + ' ngày' : 'không cấu hình'}.${selected?.due ? ' Ngày dự kiến mũi này: ' + selected.due : ''}` : '';
        const start = parse(day.value);
        next.readOnly = mode.value !== 'MANUAL';
        if (mode.value === 'NONE') {
            next.value = '';
            hint.textContent = 'Không tạo nhắc tiêm cho bản ghi này.';
        } else if (mode.value === 'AUTO') {
            next.value = '';
            hint.textContent = 'Đã hết đợt cơ bản và không cấu hình mũi nhắc lại; không đặt ngày tiếp theo.';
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
    [vaccine, day, mode, next, course, dose].filter(Boolean).forEach(input => input.addEventListener('change', () => {
        if (input === vaccine && course) course.value = '';
        update();
        if (input === course) vaccine.dispatchEvent(new Event('vaccination-course-change'));
    }));
    update();
})();
