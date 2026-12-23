from pathlib import Path
from uuid import uuid4

from flask import current_app

from app.admin.routes import (
    delete_old_uploaded_avatar,
    process_avatar_image,
    validate_avatar_image,
)
from app.extensions import db


DEFAULT_AVATAR = "images/avatars/avatar-default.webp"
PRESET_AVATARS = (
    (DEFAULT_AVATAR, "Mặc định"),
    ("images/avatars/avatar-cat.webp", "Mèo dễ thương"),
    ("images/avatars/avatar-dog.webp", "Cún cưng"),
    ("images/avatars/avatar-paw.webp", "Dấu chân"),
)


def apply_user_avatar_update(user, avatar_source, preset_avatar, avatar_file):
    """Cập nhật ảnh đại diện cho user bằng preset hoặc upload, tái sử dụng kiểm tra ảnh từ admin.

    Trả về (ok: bool, message: str).
    """
    old_avatar_path = user.avatarUrl
    uploaded_file_path = None

    if avatar_source == "preset":
        allowed = {path for path, _ in PRESET_AVATARS}
        if preset_avatar not in allowed:
            return False, "Ảnh đại diện được chọn không hợp lệ."
        new_avatar_path = None if preset_avatar == DEFAULT_AVATAR else preset_avatar

    elif avatar_source == "upload":
        is_valid, image_format = validate_avatar_image(avatar_file)
        if not is_valid:
            return False, image_format

        extension_map = {"JPEG": "jpg", "PNG": "png", "WEBP": "webp"}
        extension = extension_map[image_format]
        filename = f"user-{user.userID}-{uuid4().hex[:10]}.{extension}"
        upload_dir = Path(current_app.static_folder) / "uploads" / "avatars"
        upload_dir.mkdir(parents=True, exist_ok=True)
        save_path = upload_dir / filename

        avatar_file.save(save_path)
        uploaded_file_path = save_path

        try:
            process_avatar_image(save_path, image_format)
        except (OSError, ValueError):
            try:
                save_path.unlink()
            except OSError:
                pass
            return False, "Không thể xử lý ảnh đại diện."

        new_avatar_path = f"uploads/avatars/{filename}"
    else:
        return False, "Vui lòng chọn kiểu cập nhật ảnh đại diện."

    try:
        user.avatarUrl = new_avatar_path
        db.session.commit()
    except Exception:
        db.session.rollback()
        if uploaded_file_path and uploaded_file_path.exists():
            try:
                uploaded_file_path.unlink()
            except OSError:
                pass
        return False, "Không thể cập nhật ảnh đại diện lúc này."

    if old_avatar_path and old_avatar_path != new_avatar_path:
        delete_old_uploaded_avatar(old_avatar_path)

    return True, "Đã cập nhật ảnh đại diện thành công."
