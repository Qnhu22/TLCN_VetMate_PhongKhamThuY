(() => {
    'use strict';
    const script = document.querySelector('script[data-availability-url]');
    const pet = document.getElementById('petID');
    const service = document.getElementById('serviceID');
    const day = document.getElementById('scheduledDate');
    const vet = document.getElementById('veterinarianID');
    const time = document.getElementById('startTime');
    const message = document.getElementById('bookingTimeMessage');
    const priceMessage = document.getElementById('bookingPriceMessage');
    if (!script || !pet || !service || !day || !vet || !time || !message) return;
    let controller;
    let version = 0;
    let savedVet = vet.dataset.selected || '';
    let savedTime = time.dataset.selectedTime || '';
    const submit = time.form.querySelector('button[type="submit"]');
    async function load(resetDoctor) {
        const current = ++version;
        if (controller) controller.abort();
        const wantedVet = resetDoctor ? '' : (vet.value || savedVet);
        const wantedTime = time.value || savedTime;
        savedVet = savedTime = '';
        time.replaceChildren(new Option('-- Chọn giờ khám --', ''));
        time.disabled = true;
        if (submit) submit.disabled = true;
        if (resetDoctor) vet.replaceChildren(new Option('Bác sĩ phù hợp còn giờ trống', ''));
        if (!pet.value || !service.value || !day.value) {
            message.textContent = 'Chọn thú cưng, dịch vụ và ngày để xem giờ trống thực tế.';
            if (priceMessage) priceMessage.textContent = 'Giá sẽ được tra theo khung giờ dự kiến.';
            return;
        }
        controller = new AbortController();
        const params = new URLSearchParams({petID: pet.value, serviceID: service.value,
            scheduledDate: day.value, veterinarianID: wantedVet, startTime: wantedTime});
        message.textContent = 'Đang kiểm tra lịch làm và giờ trống...';
        if (priceMessage) priceMessage.textContent = 'Đang kiểm tra giá dự kiến...';
        try {
            const response = await fetch(`${script.dataset.availabilityUrl}?${params}`, {
                signal: controller.signal, cache: 'no-store', headers: {'Accept': 'application/json'}
            });
            if (!response.ok) throw new Error('unavailable');
            const result = await response.json();
            if (current !== version) return;
            vet.replaceChildren(new Option('Bác sĩ phù hợp còn giờ trống', ''));
            for (const doctor of result.doctors) vet.add(new Option(doctor.name, String(doctor.id)));
            if ([...vet.options].some(option => option.value === wantedVet)) vet.value = wantedVet;
            for (const slot of result.slots) time.add(new Option(slot, slot));
            if (result.slots.includes(wantedTime)) time.value = wantedTime;
            time.disabled = result.slots.length === 0;
            if (submit) submit.disabled = result.slots.length === 0;
            if (priceMessage) priceMessage.textContent = result.estimatedPrice == null
                ? 'Chưa có giá hợp lệ tại khung giờ dự kiến.'
                : `Giá dự kiến: ${Number(result.estimatedPrice).toLocaleString('vi-VN')}đ. Giá chốt lúc bắt đầu thực hiện.`;
            if (submit && result.estimatedPrice == null) submit.disabled = true;
            message.textContent = result.slots.length
                ? 'Giờ theo lịch làm, nghỉ phép và lịch đã giữ chỗ; đặt trước ít nhất 60 phút.'
                : 'Không còn giờ phù hợp. Vui lòng chọn ngày hoặc bác sĩ khác.';
        } catch (error) {
            if (current === version && error.name !== 'AbortError') {
                message.textContent = 'Chưa tải được giờ trống. Kiểm tra lại lựa chọn hoặc tải lại trang.';
                if (priceMessage) priceMessage.textContent = 'Chưa lấy được giá dự kiến.';
            }
        }
    }
    [pet, service, day].forEach(input => input.addEventListener('change', () => load(true)));
    vet.addEventListener('change', () => load(false));
    time.addEventListener('change', () => load(false));
    load(false);
})();
