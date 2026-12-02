
"""Quy tắc nghiệp vụ lịch hẹn dùng chung của VetMate."""

from datetime import datetime, timedelta

from app.booking.scheduling import (
    LOCAL_TZ,
    ONLINE_BOOKING_MIN_LEAD_MINUTES,
)


# =====================================================
# 1. HẰNG SỐ NGHIỆP VỤ
# =====================================================

ACTIVE_APPOINTMENT_STATUSES = frozenset({
    "PENDING",
    "CONFIRMED",
    "CHECKED_IN",
    "IN_PROGRESS",
})

FINAL_APPOINTMENT_STATUSES = frozenset({
    "COMPLETED",
    "CANCELLED",
    "NO_SHOW",
})

PROCESSING_APPOINTMENT_STATUSES = frozenset({
    "CHECKED_IN",
    "IN_PROGRESS",
})

GROUP_UPCOMING = "upcoming"
GROUP_ATTENTION = "attention"
GROUP_HISTORY = "history"


# =====================================================
# 2. XỬ LÝ THỜI GIAN
# =====================================================

def local_now():
    """Thời điểm hiện tại theo múi giờ Việt Nam."""
    return datetime.now(LOCAL_TZ)


def normalize_now(now=None):
    """Chuẩn hóa thời điểm dùng để kiểm tra nghiệp vụ."""

    if now is None:
        return local_now()

    if now.tzinfo is None:
        raise ValueError(
            "Thời điểm kiểm tra phải có múi giờ."
        )

    return now.astimezone(LOCAL_TZ)


def appointment_start_at(appointment):
    """Kết hợp ngày khám và giờ bắt đầu."""

    if (
        appointment.scheduledDate is None
        or appointment.startTime is None
    ):
        return None

    return datetime.combine(
        appointment.scheduledDate,
        appointment.startTime,
        LOCAL_TZ,
    )


def appointment_end_at(appointment):
    """Kết hợp ngày khám và giờ kết thúc dự kiến."""

    if (
        appointment.scheduledDate is None
        or appointment.endTime is None
    ):
        return None

    return datetime.combine(
        appointment.scheduledDate,
        appointment.endTime,
        LOCAL_TZ,
    )


def has_appointment_started(appointment, now=None):
    """Đã đến hoặc qua giờ bắt đầu dự kiến."""

    now = normalize_now(now)
    start_at = appointment_start_at(appointment)

    if start_at is not None:
        return now >= start_at

    # Dữ liệu cũ hoặc lịch không có giờ bắt đầu.
    # Chỉ coi là quá hạn khi đã qua ngày khám.
    return (
        appointment.scheduledDate is not None
        and appointment.scheduledDate < now.date()
    )


def has_appointment_ended(appointment, now=None):
    """Đã đến hoặc qua giờ kết thúc dự kiến."""

    now = normalize_now(now)
    end_at = appointment_end_at(appointment)

    if end_at is None:
        return False

    return now >= end_at


# =====================================================
# 3. PHÂN NHÓM LỊCH HẸN
# =====================================================

def get_appointment_group(appointment, now=None):
    """
    Mỗi lịch chỉ thuộc một nhóm hiển thị.

    upcoming: Lịch sắp tới / đang xử lý.
    attention: Lịch hẹn cần chú ý.
    history: Lịch sử lịch hẹn.
    """

    now = normalize_now(now)
    status = appointment.status

    if status in FINAL_APPOINTMENT_STATUSES:
        return GROUP_HISTORY

    if status in PROCESSING_APPOINTMENT_STATUSES:
        return GROUP_UPCOMING

    if status in {"PENDING", "CONFIRMED"}:
        if has_appointment_started(appointment, now):
            return GROUP_ATTENTION

        return GROUP_UPCOMING

    # Không âm thầm đưa trạng thái lạ vào lịch sử.
    return GROUP_ATTENTION


def get_attention_label(appointment, now=None):
    """Nhãn cảnh báo ngắn dùng chung cho hai vai trò."""

    now = normalize_now(now)

    if get_appointment_group(
        appointment, now
    ) != GROUP_ATTENTION:
        return None

    if appointment.status == "PENDING":
        return "Quá giờ xác nhận"

    if appointment.status == "CONFIRMED":

        if has_appointment_ended(appointment, now):
            return "Hết khung giờ"

        return "Chưa check-in"

    return "Cần chú ý"


def get_attention_reason(appointment, now=None):
    """Giải thích lý do lịch hẹn cần được chú ý."""

    now = normalize_now(now)

    label = get_attention_label(appointment, now)

    if label is None:
        return None

    if appointment.status == "PENDING":
        return (
            "Đã đến hoặc quá giờ khám nhưng lịch hẹn "
            "chưa được xác nhận. Không thể xác nhận "
            "lịch tại khung giờ ban đầu."
        )

    if appointment.status == "CONFIRMED":

        if has_appointment_ended(appointment, now):
            return (
                "Đã hết khung giờ khám dự kiến nhưng "
                "chưa ghi nhận check-in. Phòng khám "
                "cần kiểm tra tình trạng thực tế "
                "để có phương án xử lý phù hợp."
            )

        return (
            "Đã đến hoặc qua giờ bắt đầu khám "
            "nhưng chưa ghi nhận check-in."
        )

    return "Lịch hẹn cần được phòng khám kiểm tra."


# =====================================================
# 4. QUYỀN THAO TÁC CỦA CHỦ NUÔI
# =====================================================

def can_owner_edit(appointment, now=None):
    """
    Chủ nuôi chỉ chỉnh sửa trực tiếp lịch online
    đang chờ xác nhận và chưa đến giờ khám.
    """

    now = normalize_now(now)

    if (
        appointment.status != "PENDING"
        or appointment.appointmentType != "SCHEDULED"
        or appointment.bookingSource != "ONLINE"
    ):
        return False

    start_at = appointment_start_at(appointment)

    return (
        start_at is not None
        and now < start_at
    )


def can_owner_cancel(appointment, now=None):
    """
    Chỉ cho phép chủ nuôi hủy trực tiếp
    lịch PENDING trước giờ khám.

    Lịch CONFIRMED phải gửi yêu cầu hủy,
    không phân biệt thời gian còn lại.
    """

    now = normalize_now(now)

    if (
        appointment.appointmentType != "SCHEDULED"
        or appointment.status != "PENDING"
    ):
        return False

    start_at = appointment_start_at(appointment)

    return (
        start_at is not None
        and now < start_at
    )

def is_valid_online_start(start_at, now=None):
    """Giờ khám mới phải cách hiện tại ít nhất 60 phút."""

    now = normalize_now(now)

    if start_at is None:
        return False

    start_at = normalize_now(start_at)

    return (
        start_at >= now + timedelta(
            minutes=ONLINE_BOOKING_MIN_LEAD_MINUTES
        )
    )


# =====================================================
# 5. QUYỀN XÁC NHẬN CỦA LỄ TÂN
# =====================================================

def can_receptionist_confirm(appointment, now=None):
    """Chỉ xác nhận lịch online hợp lệ, chưa đến giờ."""

    now = normalize_now(now)

    if (
        appointment.status != "PENDING"
        or appointment.appointmentType != "SCHEDULED"
        or appointment.bookingSource != "ONLINE"
    ):
        return False

    start_at = appointment_start_at(appointment)

    return (
        start_at is not None
        and now < start_at
    )

def can_receptionist_mark_no_show(
    appointment,
    now=None
):
    """
    Chỉ ghi nhận NO_SHOW đối với lịch đã xác nhận,
    đã hết khung giờ và chưa được tiếp nhận.
    """

    now = normalize_now(now)

    if (
        appointment.status != "CONFIRMED"
        or appointment.appointmentType != "SCHEDULED"
        or appointment.checkedInAt is not None
        or appointment.queueEntry is not None
    ):
        return False

    start_at = appointment_start_at(appointment)
    end_at = appointment_end_at(appointment)

    if (
        start_at is None
        or end_at is None
        or end_at <= start_at
    ):
        return False

    return now >= end_at

# =====================================================
# 6. TỔNG HỢP THÔNG TIN HIỂN THỊ
# =====================================================

def get_appointment_policy(appointment, now=None):
    """Dữ liệu nghiệp vụ dùng cho route và template."""

    now = normalize_now(now)

    group = get_appointment_group(
        appointment, now
    )

    return {
        "group": group,

        "needs_attention": (
            group == GROUP_ATTENTION
        ),

        "attention_reason": get_attention_reason(
            appointment, now
        ),
        
        "attention_label": get_attention_label(
            appointment, now
        ),

        "has_started": has_appointment_started(
            appointment, now
        ),

        "has_ended": has_appointment_ended(
            appointment, now
        ),

        "can_edit": can_owner_edit(
            appointment, now
        ),

        "can_cancel": can_owner_cancel(
            appointment, now
        ),

        "can_confirm": can_receptionist_confirm(
            appointment, now
        ),
        
        "can_mark_no_show": can_receptionist_mark_no_show(
            appointment, now
        ),

        "start_at": appointment_start_at(
            appointment
        ),

        "end_at": appointment_end_at(
            appointment
        ),
    }
