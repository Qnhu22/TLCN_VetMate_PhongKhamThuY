"""Module form protection, following the existing veterinarian convention."""
import hmac
import secrets

from flask import abort, request, session


def csrf_token():
    token = session.get("manager_csrf")
    if not token:
        token = secrets.token_urlsafe(32)
        session["manager_csrf"] = token
    return token


def validate_csrf():
    expected = session.get("manager_csrf", "")
    received = request.form.get("csrf_token", "")
    if (not expected or not received or not received.isascii()
            or not hmac.compare_digest(expected, received)):
        abort(400, description="Phiên xác nhận không hợp lệ. Hãy tải lại trang và thử lại.")
