(() => {
    const $ = id => document.getElementById(id);

    const form = $('vm-edit-form');
    const dialog = $('vm-cancel-dialog');

    // =====================================================
    // 1. HỘP THOẠI HỦY LỊCH HẸN
    // =====================================================

    $('vm-cancel-toggle')?.addEventListener('click', () => {
        dialog.showModal();
    });

    $('vm-cancel-close')?.addEventListener('click', () => {
        dialog.close();
    });


    // =====================================================
    // 2. SAO CHÉP MÃ LỊCH HẸN
    // =====================================================

    $('vm-copy-code')?.addEventListener('click', async () => {
        try {
            await navigator.clipboard.writeText(
                $('vm-copy-code').dataset.code
            );

            $('vm-copy-result').textContent = 'Đã sao chép.';
        } catch {
            $('vm-copy-result').textContent =
                $('vm-copy-code').dataset.code;
        }
    });


    // Nếu lịch hẹn không có quyền chỉnh sửa
    // thì không cần xử lý các chức năng bên dưới.
    if (!form) return;


    // =====================================================
    // 3. KHAI BÁO CÁC TRƯỜNG CHỈNH SỬA
    // =====================================================

    const pet = $('edit-pet');
    const service = $('edit-service');
    const day = $('edit-day');
    const vet = $('edit-vet');
    const time = $('edit-time');
    const note = $('vm-availability-note');
    const save = $('vm-save');

    let dirty = false;
    let seq = 0;
    let submitting = false;


    // =====================================================
    // 4. CHUYỂN ĐỔI CHẾ ĐỘ XEM / CHỈNH SỬA
    // =====================================================

    function toggle(on) {
        form.hidden = !on;

        document.querySelectorAll('.vm-edit-field')
            .forEach(el => {
                el.hidden = !on;
            });

        document.querySelectorAll('.vm-read-field')
            .forEach(el => {
                el.hidden = on;
            });

        for (const id of [
            'vm-edit-toggle',
            'vm-cancel-toggle'
        ]) {
            if ($(id)) {
                $(id).hidden = on;
            }
        }

        save.hidden = !on;
        $('vm-edit-discard').hidden = !on;
    }


    // =====================================================
    // 5. CẬP NHẬT BÁC SĨ VÀ KHUNG GIỜ KHẢ DỤNG
    // =====================================================

    async function refresh() {
        const n = ++seq;
        const oldVet = vet.value;
        const oldTime = time.value;

        save.disabled = true;

        note.textContent = 'Đang kiểm tra khung giờ…';

        try {
            const params = new URLSearchParams({
                appointmentID: form.dataset.id,
                petID: pet.value,
                serviceID: service.value,
                scheduledDate: day.value,
                veterinarianID: oldVet
            });

            const res = await fetch(
                form.dataset.availability + '?' + params,
                {
                    cache: 'no-store'
                }
            );

            const data = await res.json();

            // Bỏ qua kết quả của yêu cầu cũ.
            if (n !== seq) return;


            // -------------------------------------------------
            // Cập nhật danh sách bác sĩ
            // -------------------------------------------------

            vet.replaceChildren(
                new Option('Phòng khám sắp xếp', '')
            );

            for (const v of data.vets || []) {
                vet.add(
                    new Option(v.name, v.id)
                );
            }

            // Giữ lựa chọn bác sĩ cũ để người dùng
            // biết bác sĩ đó hiện không còn khả dụng.
            if (
                oldVet &&
                !Array.from(vet.options).some(
                    o => o.value === oldVet
                )
            ) {
                vet.add(
                    new Option(
                        'Bác sĩ đã chọn (chưa khả dụng)',
                        oldVet
                    )
                );
            }

            vet.value = oldVet;


            // -------------------------------------------------
            // Cập nhật danh sách khung giờ
            // -------------------------------------------------

            time.replaceChildren(
                new Option('Chọn giờ khám', '')
            );

            for (const slot of data.slots || []) {
                time.add(
                    new Option(slot, slot)
                );
            }

            // Giữ khung giờ ban đầu để chủ nuôi vẫn có thể
            // chỉnh sửa lý do khám hoặc ghi chú.
            //
            // Backend sẽ kiểm tra lại nếu có thay đổi
            // thú cưng, dịch vụ, bác sĩ hoặc khung giờ.

            if (
                day.value === form.dataset.originalDay &&
                !Array.from(time.options).some(
                    o => o.value === form.dataset.originalTime
                )
            ) {
                time.add(
                    new Option(
                        form.dataset.originalTime +
                        ' (giờ hiện tại)',
                        form.dataset.originalTime
                    )
                );
            }

            time.value = oldTime;

            note.textContent =
                data.error ||
                data.message ||
                '';

        } catch {
            if (n === seq) {
                note.textContent =
                    'Không tải được giờ khám. ' +
                    'Bạn có thể thử lại bằng cách đổi lựa chọn.';
            }

        } finally {
            if (n === seq) {
                save.disabled = false;
            }
        }
    }


    // =====================================================
    // 6. BẮT ĐẦU CHỈNH SỬA
    // =====================================================

    $('vm-edit-toggle').addEventListener('click', () => {
        toggle(true);
        refresh();
    });


    // =====================================================
    // 7. HỦY CHỈNH SỬA
    // =====================================================

    $('vm-edit-discard').addEventListener('click', () => {
        if (
            !dirty ||
            confirm('Bỏ các thay đổi chưa lưu?')
        ) {
            dirty = false;

            location.href = location.pathname;
        }
    });


    // =====================================================
    // 8. THEO DÕI THAY ĐỔI THÔNG TIN
    // =====================================================

    for (const el of [pet, service, day, vet]) {
        el.addEventListener('change', refresh);
    }

    for (const el of Array.from(form.elements)) {
        el.addEventListener('input', () => {
            dirty = true;
        });
    }


    // =====================================================
    // 9. CẢNH BÁO KHI RỜI TRANG MÀ CHƯA LƯU
    // =====================================================

    window.addEventListener('beforeunload', e => {
        if (dirty && !submitting) {
            e.preventDefault();
            e.returnValue = '';
        }
    });


    // =====================================================
    // 10. NGĂN GỬI FORM NHIỀU LẦN
    // =====================================================

    form.addEventListener('submit', e => {
        if (submitting) {
            e.preventDefault();
            return;
        }

        submitting = true;
        save.disabled = true;
    });


    // =====================================================
    // 11. KHÔI PHỤC CHẾ ĐỘ CHỈNH SỬA KHI LƯU THẤT BẠI
    // =====================================================

    if (!form.hidden) {
        refresh();
    }

})();