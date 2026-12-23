import json
import os
import socket
import urllib.request

from flask import current_app, url_for
from flask_mail import Message

from app.extensions import mail


def _deliver_email(subject, recipient_email, body, html_body=None):
    """Gửi email qua HTTPS API (Brevo/Resend) nếu cấu hình, hoặc SMTP có timeout ngắn."""
    sender = (
        os.getenv("MAIL_DEFAULT_SENDER")
        or current_app.config.get("MAIL_DEFAULT_SENDER")
        or os.getenv("MAIL_USERNAME")
        or "no-reply@vetmate.id.vn"
    )

    brevo_key = os.getenv("BREVO_API_KEY", "").strip()
    if brevo_key:
        data = {
            "sender": {"name": "VetMate", "email": sender},
            "to": [{"email": recipient_email}],
            "subject": subject,
            "textContent": body,
        }
        if html_body:
            data["htmlContent"] = html_body
        payload = json.dumps(data).encode("utf-8")
        req = urllib.request.Request(
            "https://api.brevo.com/v3/smtp/email",
            data=payload,
            headers={
                "api-key": brevo_key,
                "Content-Type": "application/json",
                "Accept": "application/json",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=10) as resp:
            if resp.status >= 400:
                raise RuntimeError(f"Brevo API error: HTTP {resp.status}")
        return

    resend_key = os.getenv("RESEND_API_KEY", "").strip()
    if resend_key:
        from_addr = os.getenv("RESEND_FROM_EMAIL", "").strip() or f"VetMate <{sender}>"
        data = {
            "from": from_addr,
            "to": [recipient_email],
            "subject": subject,
            "text": body,
        }
        if html_body:
            data["html"] = html_body
        payload = json.dumps(data).encode("utf-8")
        req = urllib.request.Request(
            "https://api.resend.com/emails",
            data=payload,
            headers={
                "Authorization": f"Bearer {resend_key}",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=10) as resp:
            if resp.status >= 400:
                raise RuntimeError(f"Resend API error: HTTP {resp.status}")
        return

    message = Message(
        subject=subject,
        recipients=[recipient_email],
        body=body,
    )
    prev_timeout = socket.getdefaulttimeout()
    socket.setdefaulttimeout(8.0)
    try:
        mail.send(message)
    finally:
        socket.setdefaulttimeout(prev_timeout)


def send_verification_otp(
    recipient_email,
    full_name,
    otp,
):
    """Gửi OTP xác minh email đăng ký."""

    subject = "Mã xác minh tài khoản VetMate"

    body = f"""
Xin chào {full_name},

Mã xác minh VetMate của bạn là:

{otp}

Mã này có hiệu lực trong 5 phút.

Nếu bạn không thực hiện yêu cầu này,
vui lòng bỏ qua email.

VetMate
""".strip()

    _deliver_email(subject, recipient_email, body)


def send_password_reset_otp(
    recipient_email,
    full_name,
    otp,
):
    """Gửi OTP đặt lại mật khẩu."""

    subject = "Mã đặt lại mật khẩu VetMate"

    body = f"""
Xin chào {full_name},

VetMate đã nhận được yêu cầu
đặt lại mật khẩu cho tài khoản của bạn.

Mã OTP xác minh của bạn là:

{otp}

Mã này có hiệu lực trong 5 phút.

Nếu bạn không yêu cầu đặt lại mật khẩu,
vui lòng bỏ qua email này.
Mật khẩu hiện tại của bạn sẽ không bị thay đổi.

VetMate
""".strip()

    _deliver_email(subject, recipient_email, body)


def send_customer_activation_otp(
    recipient_email,
    full_name,
    otp,
    activation_url,
):
    """Gửi OTP kích hoạt tài khoản do lễ tân tạo."""

    subject = "Kích hoạt tài khoản VetMate"

    body = f"""
Xin chào {full_name},

Phòng khám VetMate đã tạo hồ sơ khách hàng
cho bạn bằng địa chỉ email này.

Để xác minh email và tự thiết lập mật khẩu,
vui lòng truy cập:

{activation_url}

Mã OTP kích hoạt của bạn là:

{otp}

Mã OTP có hiệu lực trong 5 phút.

Nếu mã hết hạn, bạn có thể yêu cầu gửi lại
mã mới tại trang kích hoạt.

Nếu bạn không yêu cầu tạo tài khoản này,
vui lòng liên hệ phòng khám VetMate.

Trân trọng,
VetMate
""".strip()

    _deliver_email(subject, recipient_email, body)


def send_customer_already_active_email(
    recipient_email,
    full_name,
):
    """Thông báo tài khoản đã được kích hoạt."""

    login_url = url_for(
        "auth.login",
        _external=True,
    )

    subject = "VetMate - Tài khoản của bạn đã được kích hoạt"

    body = f"""Xin chào {full_name},

VetMate nhận được yêu cầu gửi lại liên kết kích hoạt
cho địa chỉ email này.

Tài khoản VetMate của bạn đã được kích hoạt trước đó.
Bạn không cần xác minh email hoặc tạo mật khẩu mới.

Vui lòng đăng nhập tại:
{login_url}

Nếu bạn quên mật khẩu, hãy sử dụng chức năng
"Quên mật khẩu" tại trang đăng nhập.

Nếu bạn không thực hiện yêu cầu này,
bạn có thể bỏ qua email.

Trân trọng,
VetMate
"""

    _deliver_email(subject, recipient_email, body)
