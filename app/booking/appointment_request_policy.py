
"""Shared rules for appointment requests."""
from dataclasses import dataclass
from datetime import datetime, time, timedelta
from zoneinfo import ZoneInfo

LOCAL_TZ = ZoneInfo("Asia/Ho_Chi_Minh")

WORK_SESSIONS = (
    (time(7, 30), time(12, 0)),
    (time(13, 0), time(17, 0)),
)

OWNER_RESPONSE_MINUTES = 60
RECEPTION_RESPONSE_MINUTES = 90
MIN_RESPONSE_MINUTES = 10

OWNER_REQUEST_LIMIT = 3
OWNER_REQUEST_WINDOW_MINUTES = 60


@dataclass(frozen=True)
class RequestTiming:
    expires_at: datetime
    hold_until: datetime | None
    urgent: bool
    deferred: bool


def local(value=None):
    if value is None:
        return datetime.now(LOCAL_TZ)

    if value.tzinfo is None or value.utcoffset() is None:
        raise ValueError("Thời điểm phải có múi giờ.")

    return value.astimezone(LOCAL_TZ)


def current_work_session(now, is_workday=lambda day: True):
    now = local(now)

    if not is_workday(now.date()):
        return None

    for begin, finish in WORK_SESSIONS:
        start = datetime.combine(
            now.date(), begin, LOCAL_TZ
        )
        end = datetime.combine(
            now.date(), finish, LOCAL_TZ
        )

        if start <= now < end:
            return start, end

    return None


def next_work_session(
    now,
    cutoff,
    is_workday=lambda day: True
):
    now, cutoff = local(now), local(cutoff)
    day = now.date()

    while day <= cutoff.date():
        if is_workday(day):
            for begin, finish in WORK_SESSIONS:
                start = datetime.combine(
                    day, begin, LOCAL_TZ
                )
                end = datetime.combine(
                    day, finish, LOCAL_TZ
                )

                if now < start < cutoff:
                    return start, end

        if day == cutoff.date():
            break

        day += timedelta(days=1)

    return None


def calculate_request_timing(
    kind,
    now,
    original_start,
    proposed_start,
    original_status,
    is_workday=lambda day: True
):
    now = local(now)
    original_start = local(original_start)
    proposed_start = local(proposed_start)

    if kind not in ("RESCHEDULE", "CHANGE_PROPOSAL"):
        raise ValueError("Loại yêu cầu không hợp lệ.")

    if original_status not in ("PENDING", "CONFIRMED"):
        return None

    if kind == "RESCHEDULE" and original_status != "CONFIRMED":
        return None

    if proposed_start <= now:
        return None

    if original_start <= now:
        if not (
            kind == "CHANGE_PROPOSAL"
            and original_status == "PENDING"
        ):
            return None

        cutoff = proposed_start
    else:
        cutoff = min(original_start, proposed_start)

    minimum = timedelta(minutes=MIN_RESPONSE_MINUTES)

    # Khẩn cấp chỉ dùng để phân loại và ưu tiên,
    # không làm giảm thời hạn phản hồi.
    urgent = cutoff - now < timedelta(hours=1)

    minutes = (
        OWNER_RESPONSE_MINUTES
        if kind == "RESCHEDULE"
        else RECEPTION_RESPONSE_MINUTES
    )

    session = current_work_session(now, is_workday)

    # Trong ca làm việc: giữ chỗ nếu còn đủ
    # thời gian phản hồi tối thiểu.
    if session is not None:
        _, session_end = session

        deadline = min(
            now + timedelta(minutes=minutes),
            session_end,
            cutoff
        )

        if deadline - now >= minimum:
            return RequestTiming(
                expires_at=deadline,
                hold_until=deadline,
                urgent=urgent,
                deferred=False
            )

    # Lễ tân không gửi đề xuất giữ chỗ
    # ngoài ca hoặc khi không đủ thời gian.
    if kind == "CHANGE_PROPOSAL":
        return None

    # Chủ nuôi được gửi ngoài giờ,
    # nhưng không giữ khung giờ mới.
    next_session = next_work_session(
        now, cutoff, is_workday
    )

    if next_session is None:
        return None

    next_start, next_end = next_session

    # Đánh giá mức độ khẩn cấp từ đầu ca tiếp theo.
    urgent = cutoff - next_start < timedelta(hours=1)

    # Chủ nuôi vẫn có tối đa 60 phút phản hồi,
    # giới hạn bởi giờ kết thúc ca và giờ khám.
    minutes = OWNER_RESPONSE_MINUTES

    deadline = min(
        next_start + timedelta(minutes=minutes),
        next_end,
        cutoff
    )

    if deadline - next_start < minimum:
        return None

    return RequestTiming(
        expires_at=deadline,
        hold_until=None,
        urgent=urgent,
        deferred=True
    )


def response_deadline(
    kind,
    now,
    original_start,
    proposed_start,
    original_status,
    is_workday=lambda day: True
):
    """Compatibility helper: return response deadline only."""

    timing = calculate_request_timing(
        kind,
        now,
        original_start,
        proposed_start,
        original_status,
        is_workday
    )

    return timing.expires_at if timing else None


def can_request_cancel(a, now=None):
    return (
        a.status == "CONFIRMED"
        and a.appointmentType == "SCHEDULED"
        and a.checkedInAt is None
        and a.queueEntry is None
        and a.endTime is not None
        and a.endTime > a.startTime
        and local(now) < datetime.combine(
            a.scheduledDate,
            a.startTime,
            LOCAL_TZ
        )
    )


def is_effectively_pending(r, now=None):
    return (
        r.status == "PENDING"
        and (
            r.expiresAt is None
            or local(now) < local(r.expiresAt)
        )
    )


def is_active_hold(r, now=None):
    now = local(now)

    return (
        r.requestType in (
            "RESCHEDULE",
            "CHANGE_PROPOSAL"
        )
        and is_effectively_pending(r, now)
        and r.holdUntil is not None
        and now < local(r.holdUntil)
    )
