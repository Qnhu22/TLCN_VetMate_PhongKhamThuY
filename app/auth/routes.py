from app.audit import record_auth_event
import re
from datetime import datetime, timezone, timedelta

from flask import (
    flash,
    redirect,
    render_template,
    request,
    url_for,
    session,
    current_app,
    abort,
)
from flask_login import (
    current_user,
    login_user,
    logout_user,
)

from sqlalchemy import select
from werkzeug.security import (
    check_password_hash,
    generate_password_hash,
)

from app.auth.otp_service import (
    EMAIL_VERIFICATION,
    OTP_RESEND_COOLDOWN_SECONDS,
    PASSWORD_RESET,
    CUSTOMER_ACTIVATION,
    create_otp_token,
    get_active_token,
    mark_token_used,
    verify_otp,
    verify_customer_activation_otp,
    can_resend_customer_activation,
)

from app.auth.csrf import (
    get_activation_csrf_token,
    validate_activation_csrf,
)

from app.auth.email_service import (
    send_verification_otp,
    send_password_reset_otp,
    send_customer_activation_otp,
    send_customer_already_active_email,
)

from app.auth.activation_service import (
    create_activation_link,
    hash_activation_token,
    aware_utc,
    utc_now,
    consume_activation_link,
)

from app.auth import auth_bp
from app.extensions import db, limiter
from app.models import (
    Role,
    User,
    OwnerProfile,
    CustomerActivationLink,
)
from app.models.verification_token import VerificationToken


def get_default_route(user):
    """Điều hướng người dùng theo vai trò sau đăng nhập."""

    if user.has_role("SYSTEM_ADMIN"):
        return url_for("admin.dashboard")

    if user.has_role("VETERINARIAN"):
        for permission, endpoint in (
            ("VET_DASHBOARD_VIEW", "veterinarian.dashboard"),
            ("VET_SCHEDULE_VIEW_SELF", "veterinarian.working_schedules"),
            ("VET_LEAVE_VIEW_SELF", "veterinarian.leaves"),
            ("VET_LEAVE_CREATE_SELF", "veterinarian.leave_create"),
        ):
            if user.has_permission(permission):
                return url_for(endpoint)
    if user.status == "ACTIVE" and user.has_role("CLINIC_MANAGER"):
        for permission, endpoint in (
            ("QLPK_DASHBOARD_VIEW", "manager.dashboard"),
            ("QLPK_STAFF_VIEW", "manager.staff_list"),
            ("QLPK_STAFF_MANAGE", "manager.staff_create"),
            ("QLPK_SERVICE_VIEW", "manager.services"),
            ("QLPK_SERVICE_MANAGE", "manager.service_edit"),
            ("QLPK_PRICE_MANAGE", "manager.prices"),
            ("QLPK_SCHEDULE_VIEW", "manager.schedules"),
            ("QLPK_SCHEDULE_MANAGE", "manager.schedule_edit"),
            ("QLPK_TEAM_MANAGE", "manager.schedule_teams"),
            ("QLPK_LEAVE_VIEW", "manager.leaves"),
            ("QLPK_APPOINTMENT_VIEW", "manager.manager_appointments"),
            ("QLPK_INVENTORY_VIEW", "manager.inventory_categories"),
            ("QLPK_PRODUCT_MANAGE", "manager.inventory_product_edit"),
            ("QLPK_SUPPLIER_MANAGE", "manager.inventory_supplier_edit"),
            ("QLPK_STOCK_VIEW", "manager.stock_index"),
            ("QLPK_REPORT_VIEW", "manager.reports"),
        ):
            if user.has_permission(permission):
                return url_for(endpoint)
    if user.has_role("RECEPTIONIST"):
        return url_for("receptionist.dashboard")

    return url_for("main.home")


@auth_bp.route("/working-role", methods=["GET", "POST"])
def choose_working_role():
    from app.auth.csrf import get_activation_csrf_token, validate_activation_csrf
    if not current_user.is_authenticated or current_user.status != "ACTIVE":
        return redirect(url_for("auth.login"))
    codes = current_user.assigned_role_codes()
    if request.method == "POST":
        validate_activation_csrf()
        code = request.form.get("role")
        if code not in codes:
            abort(403)
        previous = current_user.working_role()
        session["working_role"] = code
        if previous != code:
            record_auth_event(current_user, "ROLE_SWITCH", before={"roleCode": previous}, after={"roleCode": code})
            db.session.commit()
        return redirect(get_default_route(current_user), code=303)
    return render_template("auth/working_role.html", roles=[r for r in current_user.roles if r.isActive], csrf_token=get_activation_csrf_token())


def get_login_route(user):
    """Open the role overview at sign-in; its route still enforces all RBAC checks."""
    if len(user.assigned_role_codes()) > 1 and not user.working_role():
        return url_for("auth.choose_working_role")
    if not user.has_role("SYSTEM_ADMIN"):
        if user.has_role("VETERINARIAN"):
            return url_for("veterinarian.dashboard")
        if user.has_role("CLINIC_MANAGER"):
            return url_for("manager.dashboard")
    return get_default_route(user)


def get_password_reset_user():
    """Lấy user đang thực hiện quy trình reset mật khẩu."""

    user_id = session.get(
        "password_reset_user_id"
    )

    if not user_id:
        return None

    return db.session.get(
        User,
        user_id,
    )


def clear_password_reset_session():
    """Xóa trạng thái reset mật khẩu khỏi session."""

    session.pop(
        "password_reset_user_id",
        None,
    )

    session.pop(
        "password_reset_verified",
        None,
    )
    
EMAIL_PATTERN = re.compile(
    r"^[^@\s]+@[^@\s]+\.[^@\s]+$"
)


def is_valid_email(email):
    """Kiểm tra định dạng email cơ bản."""

    if not email:
        return False

    return bool(
        EMAIL_PATTERN.fullmatch(
            email.strip()
        )
    )

@auth_bp.route(
    "/login",
    methods=["GET", "POST"],
)
def login():
    """Đăng nhập vào VetMate."""

    if current_user.is_authenticated:
        return redirect(
            get_login_route(current_user)
        )

    if request.method == "GET":
        from urllib.parse import urlsplit, parse_qs
        from app.shop.catalog import positive_id
        session.pop("shop_booking_return", None)
        try:
            target = urlsplit(request.args.get("next", ""))
            if not target.scheme and not target.netloc and target.path == url_for("booking.create_appointment"):
                raw = parse_qs(target.query).get("product_id", [None])[0]
                if raw:
                    session["shop_booking_return"] = positive_id(raw)
        except ValueError:
            pass

    if request.args.get("shop_cart") == "1":
        session["shop_cart_return"] = True

    if request.method == "POST":
        email = (
            request.form
            .get("email", "")
            .strip()
            .lower()
        )

        password = request.form.get(
            "password",
            "",
        )

        remember = (
            (request.form.get("remember") or "").strip().lower()
            in ("on", "true", "1", "yes")
        )

        if not email or not password:
            flash(
                "Vui lòng nhập email và mật khẩu.",
                "error",
            )

            return render_template(
                "auth/login.html"
            )

        user = User.query.filter_by(
            email=email
        ).first()

        if (
            user is None
            or not check_password_hash(
                user.passwordHash,
                password,
            )
        ):
            flash(
                "Email hoặc mật khẩu không đúng.",
                "error",
            )

            return render_template(
                "auth/login.html"
            )

        if user.status == "PENDING_VERIFICATION":
            flash(
                "Tài khoản chưa xác minh email.",
                "warning",
            )

            return render_template(
                "auth/login.html"
            )

        if user.status == "LOCKED":
            flash(
                "Tài khoản đang bị khóa.",
                "error",
            )

            return render_template(
                "auth/login.html"
            )

        if user.status == "INACTIVE":
            flash(
                "Tài khoản hiện không hoạt động.",
                "error",
            )

            return render_template(
                "auth/login.html"
            )

        session.pop("working_role", None)
        login_user(user, remember=remember)

        user.lastLoginAt = datetime.now(timezone.utc)
        record_auth_event(user, "LOGIN")
        db.session.commit()

        booking_product = session.pop("shop_booking_return", None)
        cart_return = session.pop("shop_cart_return", False)
        if booking_product and user.has_role("PET_OWNER"):
            return redirect(url_for("booking.create_appointment", product_id=booking_product))
        if cart_return and user.has_role("PET_OWNER"):
            return redirect(url_for("shop.cart_page"))
        return redirect(get_login_route(user))

    return render_template(
        "auth/login.html"
    )
    
@auth_bp.route(
    "/forgot-password",
    methods=["GET", "POST"],
)
def forgot_password():
    if current_user.is_authenticated:
        return redirect(
            get_default_route(
                current_user
            )
        )

    if request.method == "GET":
        clear_password_reset_session()

        return render_template(
            "auth/forgot_password.html",
            email="",
        )

    email = (
        request.form.get(
            "email",
            ""
        )
        .strip()
        .lower()
    )

    if not email:
        return render_template(
            "auth/forgot_password.html",
            email=email,
            error="Vui lòng nhập email.",
        )

    if not is_valid_email(email):
        return render_template(
            "auth/forgot_password.html",
            email=email,
            error=(
                "Vui lòng nhập địa chỉ "
                "email hợp lệ."
            ),
        )

    user = (
        User.query
        .filter(
            db.func.lower(
                User.email
            )
            == email
        )
        .first()
    )

    # Không tiết lộ email có tồn tại hay không.
    if user is None:
        flash(
            (
                "Nếu email này được đăng ký "
                "với VetMate, mã xác minh "
                "sẽ được gửi đến email đó."
            ),
            "success",
        )

        return render_template(
            "auth/forgot_password.html",
            email="",
        )

    # Reset mật khẩu không được dùng để
    # vượt qua trạng thái khóa/vô hiệu hóa.
    if user.status in {
        "LOCKED",
        "INACTIVE",
    }:
        flash(
            (
                "Nếu tài khoản đủ điều kiện "
                "khôi phục, VetMate sẽ gửi "
                "hướng dẫn đến email đã đăng ký."
            ),
            "success",
        )

        return render_template(
            "auth/forgot_password.html",
            email="",
        )

    # Tài khoản chưa xác minh email không đi
    # qua quy trình reset password.
    if user.status == "PENDING_VERIFICATION":
        flash(
            (
                "Tài khoản này chưa hoàn tất "
                "xác minh email."
            ),
            "warning",
        )

        return render_template(
            "auth/forgot_password.html",
            email=email,
        )

    try:
        otp, token = create_otp_token(
            user.userID,
            PASSWORD_RESET,
        )

        send_password_reset_otp(
            recipient_email=user.email,
            full_name=user.fullName,
            otp=otp,
        )

        db.session.commit()

    except Exception:
        db.session.rollback()

        current_app.logger.exception(
            "Không thể gửi OTP reset password."
        )

        return render_template(
            "auth/forgot_password.html",
            email=email,
            error=(
                "VetMate chưa thể gửi mã "
                "xác minh lúc này. "
                "Vui lòng thử lại."
            ),
        )

    clear_password_reset_session()

    session[
        "password_reset_user_id"
    ] = user.userID

    session[
        "password_reset_verified"
    ] = False

    return redirect(
        url_for(
            "auth.verify_reset_otp"
        )
    )

@auth_bp.get("/check-email")
@limiter.limit("30 per minute")
def check_register_email():
    """Kiểm tra nhanh trạng thái email khi người dùng nhập ở trang đăng ký."""
    from flask import jsonify

    email = request.args.get("email", "").strip().lower()[:255]
    if not email or not is_valid_email(email):
        resp = jsonify({"state": "INVALID"})
        resp.headers["Cache-Control"] = "no-store"
        return resp

    user = User.query.filter(db.func.lower(User.email) == email).first()
    if user is None:
        resp = jsonify({"state": "AVAILABLE"})
        resp.headers["Cache-Control"] = "no-store"
        return resp

    if user.status == "PENDING_VERIFICATION":
        is_receptionist_created = (
            VerificationToken.query.filter_by(
                userID=user.userID,
                purpose=CUSTOMER_ACTIVATION,
            ).first() is not None
            or CustomerActivationLink.query.filter_by(
                userID=user.userID,
            ).first() is not None
        )
        if is_receptionist_created:
            payload = {
                "state": "PENDING_ACTIVATION",
                "actionUrl": url_for("auth.customer_activation_expired"),
            }
        else:
            payload = {
                "state": "PENDING_VERIFICATION",
            }
    elif user.status == "ACTIVE":
        payload = {
            "state": "ACTIVE",
            "actionUrl": url_for("auth.login"),
        }
    else:
        payload = {"state": "UNAVAILABLE"}

    resp = jsonify(payload)
    resp.headers["Cache-Control"] = "no-store"
    return resp


@auth_bp.route(
    "/register",
    methods=["GET", "POST"],
)
def register():
    """Đăng ký tài khoản chủ nuôi VetMate."""

    if current_user.is_authenticated:
        return redirect(
            get_default_route(current_user)
        )

    errors = {}

    form_data = {
        "fullName": "",
        "email": "",
        "phone": "",
    }

    if request.method == "POST":

        full_name = (
            request.form
            .get("fullName", "")
            .strip()
        )

        email = (
            request.form
            .get("email", "")
            .strip()
            .lower()
        )

        phone = (
            request.form
            .get("phone", "")
            .strip()
        )

        password = request.form.get(
            "password",
            "",
        )

        confirm_password = request.form.get(
            "confirmPassword",
            "",
        )

        terms_accepted = (
            request.form.get("termsAccepted")
            == "on"
        )

        form_data = {
            "fullName": full_name,
            "email": email,
            "phone": phone,
        }


        # full name

        if len(full_name) < 2:
            errors["fullName"] = (
                "Họ và tên phải có ít nhất 2 ký tự."
            )

        elif len(full_name) > 150:
            errors["fullName"] = (
                "Họ và tên không được vượt quá "
                "150 ký tự."
            )


        # email

        if not is_valid_email(email):
            errors["email"] = (
                "Vui lòng nhập email hợp lệ."
            )


        # phone

        if not re.fullmatch(
            r"0\d{9}",
            phone,
        ):
            errors["phone"] = (
                "Số điện thoại phải gồm 10 số "
                "và bắt đầu bằng 0."
            )


        # password

        if len(password) < 8:
            errors["password"] = (
                "Mật khẩu phải có ít nhất 8 ký tự."
            )


        # confirm password

        if confirm_password != password:
            errors["confirmPassword"] = (
                "Mật khẩu xác nhận không khớp."
            )


        # terms

        if not terms_accepted:
            errors["terms"] = (
                "Bạn cần đồng ý với điều khoản "
                "để tiếp tục."
            )


        # existing email

        existing_user = None

        if "email" not in errors:

            existing_user = (
                User.query
                .filter_by(email=email)
                .first()
            )

            if existing_user:

                if (
                    existing_user.status
                    == "PENDING_VERIFICATION"
                ):
                    is_receptionist_created = (
                        VerificationToken.query.filter_by(
                            userID=existing_user.userID,
                            purpose=CUSTOMER_ACTIVATION,
                        ).first() is not None
                        or CustomerActivationLink.query.filter_by(
                            userID=existing_user.userID,
                        ).first() is not None
                    )

                    if is_receptionist_created:
                        flash(
                            "Email này đã được phòng khám tạo hồ sơ và đang chờ kích hoạt. "
                            "Vui lòng mở liên kết trong email hoặc yêu cầu gửi lại liên kết kích hoạt mới.",
                            "warning",
                        )

                        return redirect(
                            url_for("auth.customer_activation_expired")
                        )

                    session[
                        "verification_user_id"
                    ] = existing_user.userID

                    active_token = get_active_token(
                        existing_user.userID,
                        EMAIL_VERIFICATION,
                    )

                    token_expired = True
                    if active_token is not None and active_token.expiresAt:
                        exp_at = active_token.expiresAt
                        if exp_at.tzinfo is None:
                            exp_at = exp_at.replace(tzinfo=timezone.utc)
                        token_expired = exp_at <= datetime.now(timezone.utc)

                    if token_expired:
                        try:
                            otp, _ = create_otp_token(
                                existing_user.userID,
                                EMAIL_VERIFICATION,
                            )
                            db.session.commit()
                            send_verification_otp(
                                recipient_email=existing_user.email,
                                full_name=existing_user.fullName,
                                otp=otp,
                            )
                            flash(
                                "Mã xác minh cũ đã hết hạn. VetMate đã gửi mã OTP mới đến email của bạn.",
                                "info",
                            )
                        except Exception as exc:
                            db.session.rollback()
                            print("[REGISTER RESEND ERROR]", repr(exc))
                            flash(
                                "Email này đang chờ xác minh. Vui lòng bấm Gửi lại mã nếu chưa nhận được OTP.",
                                "warning",
                            )
                    else:
                        flash(
                            "Email này đang chờ xác minh. "
                            "Bạn có thể tiếp tục nhập OTP "
                            "hoặc gửi lại mã.",
                            "warning",
                        )

                    return redirect(
                        url_for("auth.verify_email")
                    )

                else:
                    errors["email"] = (
                        "Email này đã được sử dụng."
                    )


        # validation failed

        if errors:
            return render_template(
                "auth/register.html",
                errors=errors,
                form_data=form_data,
                terms_accepted=terms_accepted,
            )


        # create user

        try:
            user = User(
                email=email,
                passwordHash=generate_password_hash(
                    password
                ),
                fullName=full_name,
                phone=phone,
                status="PENDING_VERIFICATION",
            )

            db.session.add(user)
            db.session.flush()

            from app.notifications.services import publish_admin_event
            publish_admin_event(
                "ADMIN_NEW_ACCOUNT",
                "Tài khoản mới đăng ký",
                f"Chủ nuôi {user.fullName} vừa đăng ký tài khoản (chờ xác minh email).",
                "USER",
                user.userID,
            )

            otp, verification_token = (
                create_otp_token(
                    user.userID,
                    EMAIL_VERIFICATION,
                )
            )

            db.session.commit()

        except Exception as exc:
            db.session.rollback()

            print(
                "[REGISTER ERROR]",
                repr(exc),
            )

            errors["general"] = (
                "Không thể tạo tài khoản lúc này. "
                "Vui lòng thử lại."
            )

            return render_template(
                "auth/register.html",
                errors=errors,
                form_data=form_data,
                terms_accepted=terms_accepted,
            )

        try:
            send_verification_otp(
                recipient_email=user.email,
                full_name=user.fullName,
                otp=otp,
            )

        except Exception as exc:
            print(
                "[MAIL ERROR]",
                repr(exc),
            )

            errors["general"] = (
                "Tài khoản đã được tạo nhưng "
                "chưa thể gửi mã xác minh. "
                "Vui lòng thử gửi lại OTP."
            )

            return render_template(
                "auth/register.html",
                errors=errors,
                form_data=form_data,
                terms_accepted=terms_accepted,
            )

        # temporary success

        flash(
            "Tài khoản đã được tạo và đang chờ "
            "xác minh email.",
            "success",
        )

        session["verification_user_id"] = (
            user.userID
        )

        return redirect(
            url_for("auth.verify_email")
        )


    return render_template(
        "auth/register.html",
        errors={},
        form_data=form_data,
        terms_accepted=False,
    )
    
@auth_bp.route(
    "/verify-email",
    methods=["GET", "POST"],
)
def verify_email():
    """Xác minh email bằng OTP."""

    if current_user.is_authenticated:
        return redirect(
            get_default_route(current_user)
        )

    user_id = session.get(
        "verification_user_id"
    )

    if not user_id:
        flash(
            "Phiên xác minh không hợp lệ. "
            "Vui lòng đăng ký hoặc đăng nhập lại.",
            "warning",
        )

        return redirect(
            url_for("auth.register")
        )

    user = db.session.get(
        User,
        user_id,
    )

    if user is None:
        session.pop(
            "verification_user_id",
            None,
        )

        return redirect(
            url_for("auth.register")
        )

    if (
        user.status
        != "PENDING_VERIFICATION"
    ):
        session.pop(
            "verification_user_id",
            None,
        )

        return redirect(
            url_for("auth.login")
        )

    error = None

    if request.method == "POST":

        otp = (
            request.form
            .get("otp", "")
            .strip()
        )

        if (
            not otp.isdigit()
            or len(otp) != 6
        ):
            error = (
                "Vui lòng nhập đầy đủ "
                "mã xác minh gồm 6 chữ số."
            )

        else:
            valid, result = verify_otp(
                user.userID,
                EMAIL_VERIFICATION,
                otp,
            )

            if not valid:

                if result == "EXPIRED":
                    error = (
                        "Mã xác minh đã hết hạn. "
                        "Vui lòng gửi lại mã mới."
                    )

                elif result == "NOT_FOUND":
                    error = (
                        "Không tìm thấy mã xác minh "
                        "còn hiệu lực. "
                        "Vui lòng gửi lại mã."
                    )

                else:
                    error = (
                        "Mã xác minh không chính xác."
                    )

            else:
                token = get_active_token(
                user.userID,
                EMAIL_VERIFICATION,
                )

                if token is None:
                    error = (
                        "Mã xác minh không còn "
                        "hiệu lực."
                    )

                else:
                    try:
                        pet_owner_role = (
                            Role.query
                            .filter_by(
                                roleCode="PET_OWNER",
                                isActive=True,
                            )
                            .first()
                        )

                        if pet_owner_role is None:
                            raise RuntimeError(
                                "Không tìm thấy role "
                                "PET_OWNER đang hoạt động."
                            )

                        # Đánh dấu OTP đã sử dụng.
                        mark_token_used(token)

                        # Kích hoạt tài khoản.
                        user.status = "ACTIVE"

                        # Public registration luôn là PET_OWNER.
                        if not user.has_role("PET_OWNER"):
                            user.roles.append(pet_owner_role)

                        # Tự động tạo hồ sơ chủ nuôi sau khi xác minh OTP.
                        owner = OwnerProfile.query.filter_by(
                            userID=user.userID
                        ).first()

                        if owner is None:
                            owner = OwnerProfile(
                                userID=user.userID
                            )
                            db.session.add(owner)

                        from app.notifications.services import publish_admin_event
                        publish_admin_event(
                            "ADMIN_ACCOUNT_VERIFIED",
                            "Xác minh tài khoản hoàn tất",
                            f"Chủ nuôi {user.fullName} đã hoàn tất xác minh email.",
                            "USER",
                            user.userID,
                        )

                        db.session.commit()

                    except Exception as exc:
                        db.session.rollback()

                        print(
                            "[VERIFY EMAIL ERROR]",
                            repr(exc),
                        )

                        error = (
                            "Không thể hoàn tất xác minh "
                            "tài khoản lúc này. "
                            "Vui lòng thử lại."
                        )

                    else:
                        session.pop(
                            "verification_user_id",
                            None,
                        )

                        session[
                            "registration_completed_user_id"
                        ] = user.userID

                        return redirect(
                            url_for(
                                "auth.register_success"
                            )
                        )

    token = get_active_token(
        user.userID,
        EMAIL_VERIFICATION,
    )

    expires_at = None
    resend_available_at = None

    if token is not None:
        expires_at = (
            token.expiresAt.isoformat()
        )

        if token.createdAt:
            created_at = token.createdAt

            if created_at.tzinfo is None:
                created_at = (
                    created_at.replace(
                        tzinfo=timezone.utc
                    )
                )

            resend_available_at = (
                created_at.timestamp()
                + OTP_RESEND_COOLDOWN_SECONDS
            )

    return render_template(
        "auth/verify_email.html",
        user=user,
        error=error,
        expires_at=expires_at,
        resend_available_at=resend_available_at,
    )
    
@auth_bp.post("/resend-verification")
def resend_verification():
    """Gửi lại OTP xác minh email."""

    user_id = session.get(
        "verification_user_id"
    )

    if not user_id:
        return redirect(
            url_for("auth.register")
        )

    user = db.session.get(
        User,
        user_id,
    )

    if (
        user is None
        or user.status
        != "PENDING_VERIFICATION"
    ):
        session.pop(
            "verification_user_id",
            None,
        )

        return redirect(
            url_for("auth.register")
        )

    active_token = get_active_token(
        user.userID,
        EMAIL_VERIFICATION,
    )

    now = datetime.now(
        timezone.utc
    )

    # resend cooldown - 30 seconds

    if (
        active_token is not None
        and active_token.createdAt
    ):
        created_at = (
            active_token.createdAt
        )

        if created_at.tzinfo is None:
            created_at = (
                created_at.replace(
                    tzinfo=timezone.utc
                )
            )

        elapsed = (
            now - created_at
        ).total_seconds()

        if elapsed < OTP_RESEND_COOLDOWN_SECONDS:
            return redirect(
                url_for(
                    "auth.verify_email"
                )
            )

    # create new otp

    try:
        otp, token = create_otp_token(
            user.userID,
            EMAIL_VERIFICATION,
        )

        db.session.commit()

    except Exception as exc:
        db.session.rollback()

        print(
            "[OTP RESEND ERROR]",
            repr(exc),
        )

        flash(
            "Không thể tạo mã xác minh mới.",
            "error",
        )

        return redirect(
            url_for("auth.verify_email")
        )

    # send email

    try:
        send_verification_otp(
            recipient_email=user.email,
            full_name=user.fullName,
            otp=otp,
        )

    except Exception as exc:

        print(
            "[MAIL RESEND ERROR]",
            repr(exc),
        )

        flash(
            "Chưa thể gửi mã xác minh. "
            "Vui lòng thử lại sau.",
            "error",
        )

        return redirect(
            url_for("auth.verify_email")
        )

    flash(
        "Mã xác minh mới đã được gửi.",
        "success",
    )

    return redirect(
        url_for("auth.verify_email")
    )
    
@auth_bp.get("/register-success")
def register_success():
    """Trang hoàn tất đăng ký."""

    if current_user.is_authenticated:
        return redirect(
            get_default_route(
                current_user
            )
        )

    user_id = session.get(
        "registration_completed_user_id"
    )

    if not user_id:
        return redirect(
            url_for("auth.login")
        )

    user = db.session.get(
        User,
        user_id,
    )

    if (
        user is None
        or user.status != "ACTIVE"
        or not user.has_role("PET_OWNER")
    ):
        session.pop(
            "registration_completed_user_id",
            None,
        )

        return redirect(
            url_for("auth.login")
        )

    response = render_template(
        "auth/register_success.html",
        user=user,
    )

    return response

@auth_bp.route(
    "/forgot-password/verify",
    methods=["GET", "POST"],
)
def verify_reset_otp():
    if current_user.is_authenticated:
        return redirect(
            get_default_route(
                current_user
            )
        )

    user = get_password_reset_user()

    if user is None:
        clear_password_reset_session()

        return redirect(
            url_for(
                "auth.forgot_password"
            )
        )

    # Đã xác minh thì không cho quay lại
    # sử dụng màn OTP cũ.
    if session.get(
        "password_reset_verified"
    ):
        return redirect(
            url_for(
                "auth.reset_password"
            )
        )

    token = get_active_token(
        user.userID,
        PASSWORD_RESET,
    )

    if token is None:
        flash(
            (
                "Phiên xác minh không còn "
                "hiệu lực. Vui lòng gửi "
                "mã mới."
            ),
            "warning",
        )

        return redirect(
            url_for(
                "auth.forgot_password"
            )
        )

    if request.method == "POST":
        otp = (
            request.form.get(
                "otp",
                ""
            )
            .strip()
        )

        if (
            len(otp) != 6
            or not otp.isdigit()
        ):
            error = (
                "Vui lòng nhập đầy đủ "
                "6 chữ số OTP."
            )

        else:
            is_valid, reason = verify_otp(
                user.userID,
                PASSWORD_RESET,
                otp,
            )

            if is_valid:
                active_token = (
                    get_active_token(
                        user.userID,
                        PASSWORD_RESET,
                    )
                )

                if active_token is None:
                    error = (
                        "Mã xác minh không "
                        "còn hiệu lực."
                    )

                else:
                    mark_token_used(
                        active_token
                    )

                    session[
                        "password_reset_verified"
                    ] = True

                    db.session.commit()

                    return redirect(
                        url_for(
                            "auth.reset_password"
                        )
                    )

            elif reason == "EXPIRED":
                error = (
                    "Mã OTP đã hết hạn. "
                    "Vui lòng gửi lại mã mới."
                )

            elif reason == "INVALID":
                error = (
                    "Mã OTP không chính xác. "
                    "Vui lòng kiểm tra lại."
                )

            else:
                error = (
                    "Mã OTP không còn hiệu lực. "
                    "Vui lòng gửi lại mã."
                )

    else:
        error = None

    token = get_active_token(
        user.userID,
        PASSWORD_RESET,
    )

    if token is None:
        return redirect(
            url_for(
                "auth.forgot_password"
            )
        )

    expires_at = (
        token.expiresAt.timestamp()
    )

    created_at = token.createdAt

    if created_at.tzinfo is None:
        created_at = created_at.replace(
            tzinfo=timezone.utc
        )

    resend_available_at = (
        created_at.timestamp()
        + OTP_RESEND_COOLDOWN_SECONDS
    )

    return render_template(
        "auth/forgot_password_otp.html",
        user=user,
        error=error,
        expires_at=expires_at,
        resend_available_at=(
            resend_available_at
        ),
    )
    
@auth_bp.post(
    "/forgot-password/resend"
)
def resend_reset_otp():
    if current_user.is_authenticated:
        return redirect(
            get_default_route(
                current_user
            )
        )

    user = get_password_reset_user()

    if user is None:
        clear_password_reset_session()

        return redirect(
            url_for(
                "auth.forgot_password"
            )
        )

    if session.get(
        "password_reset_verified"
    ):
        return redirect(
            url_for(
                "auth.reset_password"
            )
        )

    token = get_active_token(
        user.userID,
        PASSWORD_RESET,
    )

    if token is not None:
        created_at = token.createdAt

        if created_at.tzinfo is None:
            created_at = (
                created_at.replace(
                    tzinfo=timezone.utc
                )
            )

        elapsed = (
            datetime.now(
                timezone.utc
            )
            - created_at
        ).total_seconds()

        if (
            elapsed
            < OTP_RESEND_COOLDOWN_SECONDS
        ):
            # Không flash cảnh báo.
            # Countdown trên UI đã đủ.
            return redirect(
                url_for(
                    "auth.verify_reset_otp"
                )
            )

    try:
        otp, _ = create_otp_token(
            user.userID,
            PASSWORD_RESET,
        )

        send_password_reset_otp(
            recipient_email=user.email,
            full_name=user.fullName,
            otp=otp,
        )

        db.session.commit()

    except Exception:
        db.session.rollback()

        current_app.logger.exception(
            "Không thể gửi lại OTP reset password."
        )

        flash(
            (
                "Chưa thể gửi lại mã lúc này. "
                "Vui lòng thử lại."
            ),
            "error",
        )

        return redirect(
            url_for(
                "auth.verify_reset_otp"
            )
        )

    flash(
        (
            "VetMate đã gửi một mã OTP "
            "mới đến email của bạn."
        ),
        "success",
    )

    return redirect(
        url_for(
            "auth.verify_reset_otp"
        )
    )
    
@auth_bp.route(
    "/reset-password",
    methods=["GET", "POST"],
)
def reset_password():
    if current_user.is_authenticated:
        return redirect(
            get_default_route(
                current_user
            )
        )

    user = get_password_reset_user()

    if (
        user is None
        or not session.get(
            "password_reset_verified"
        )
    ):
        clear_password_reset_session()

        flash(
            (
                "Phiên đặt lại mật khẩu "
                "không hợp lệ hoặc đã hết hạn."
            ),
            "warning",
        )

        return redirect(
            url_for(
                "auth.forgot_password"
            )
        )

    errors = {}

    if request.method == "POST":
        password = request.form.get(
            "password",
            "",
        )

        confirm_password = (
            request.form.get(
                "confirmPassword",
                "",
            )
        )

        # password
        if len(password) < 8:
            errors["password"] = (
                "Mật khẩu phải có ít nhất "
                "8 ký tự."
            )

        # confirm password
        if confirm_password != password:
            errors["confirmPassword"] = (
                "Mật khẩu xác nhận "
                "không khớp."
            )

        if errors:
            return render_template(
                "auth/reset_password.html",
                user=user,
                errors=errors,
            )

        try:
            user.passwordHash = (
                generate_password_hash(
                    password
                )
            )

            db.session.commit()

        except Exception:
            db.session.rollback()

            current_app.logger.exception(
                "Không thể cập nhật mật khẩu."
            )

            errors["general"] = (
                "VetMate chưa thể cập nhật "
                "mật khẩu lúc này. "
                "Vui lòng thử lại."
            )

            return render_template(
                "auth/reset_password.html",
                user=user,
                errors=errors,
            )

        clear_password_reset_session()

        session[
            "password_reset_success_user_id"
        ] = user.userID

        return redirect(
            url_for(
                "auth.reset_password_success"
            )
        )

    return render_template(
        "auth/reset_password.html",
        user=user,
        errors={},
    )

@auth_bp.get(
    "/reset-password/success"
)
def reset_password_success():
    if current_user.is_authenticated:
        return redirect(
            get_default_route(
                current_user
            )
        )

    user_id = session.pop(
        "password_reset_success_user_id",
        None,
    )

    if not user_id:
        return redirect(
            url_for(
                "auth.login"
            )
        )

    return render_template(
        "auth/reset_password_success.html"
    )

@auth_bp.post("/logout")
def logout():
    """Đăng xuất khỏi VetMate."""

    if current_user.is_authenticated:
        record_auth_event(current_user, "LOGOUT")
        db.session.commit()
        logout_user()
        session.pop("working_role", None)

    return redirect(
        url_for("main.home")
    )
    
    
@auth_bp.route(
    "/customer-activation",
    methods=["GET", "POST"],
)
@limiter.limit(
    "10 per minute",
    methods=["POST"],
)
def customer_activation():


    if current_user.is_authenticated:
        return redirect(get_default_route(current_user))

    errors = {}

    raw_token = request.values.get("token", "").strip()

    def invalid_link():
        return render_template(
            "auth/customer_activation_expired.html",
            csrf_token=get_activation_csrf_token(),
        ), 400

    if (
        not raw_token
        or len(raw_token) > 128
        or not raw_token.isascii()
    ):
        return invalid_link()

    # Không để trang kích hoạt bị cache.
    def activation_response(user_email):
        response = current_app.make_response(
            render_template(
                "auth/customer_activation.html",
                errors=errors,
                form_data={"email": user_email},
                activation_token=raw_token,
                csrf_token=get_activation_csrf_token(),
            )
        )
        response.headers["Cache-Control"] = "no-store"
        response.headers["Referrer-Policy"] = "no-referrer"
        return response

    if request.method == "GET":
        link = CustomerActivationLink.query.filter_by(
            tokenHash=hash_activation_token(raw_token)
        ).first()

        if (
            link is None
            or link.usedAt is not None
            or aware_utc(link.expiresAt) <= utc_now()
        ):
            return invalid_link()

        user = db.session.get(User, link.userID)

        if (
            user is None
            or user.status != "PENDING_VERIFICATION"
            or not user.has_role("PET_OWNER")
        ):
            return invalid_link()

        return activation_response(user.email)

    validate_activation_csrf()

    otp = request.form.get("otp", "").strip()
    password = request.form.get("password", "")
    confirm_password = request.form.get(
        "confirmPassword", ""
    )

    if not (
        len(otp) == 6
        and otp.isascii()
        and otp.isdigit()
    ):
        errors["otp"] = "Mã OTP phải gồm 6 chữ số."

    if not 8 <= len(password) <= 128:
        errors["password"] = (
            "Mật khẩu phải từ 8 đến 128 ký tự."
        )

    if password != confirm_password:
        errors["confirmPassword"] = (
            "Mật khẩu xác nhận không khớp."
        )

    try:
        # Khóa liên kết để chống kích hoạt đồng thời.
        link = db.session.execute(
            select(CustomerActivationLink)
            .where(
                CustomerActivationLink.tokenHash
                == hash_activation_token(raw_token)
            )
            .with_for_update()
        ).scalars().first()

        if (
            link is None
            or link.usedAt is not None
            or aware_utc(link.expiresAt) <= utc_now()
        ):
            db.session.rollback()
            return invalid_link()

        user = db.session.execute(
            select(User)
            .where(User.userID == link.userID)
            .with_for_update()
        ).scalars().first()

        if (
            user is None
            or user.status != "PENDING_VERIFICATION"
            or not user.has_role("PET_OWNER")
        ):
            db.session.rollback()
            return invalid_link()

        if errors:
            db.session.rollback()
            return activation_response(user.email)

        valid, reason, otp_token = (
            verify_customer_activation_otp(
                user.userID,
                otp,
            )
        )

        if not valid:
            # Commit để lưu số lần nhập sai OTP.
            db.session.commit()

            if reason == "EXPIRED":
                errors["otp"] = (
                    "OTP đã hết hạn. "
                    "Vui lòng yêu cầu mã mới."
                )
            elif reason == "TOO_MANY_ATTEMPTS":
                errors["otp"] = (
                    "OTP đã bị khóa sau 5 lần nhập sai."
                )
            else:
                errors["otp"] = (
                    "OTP không chính xác hoặc "
                    "không còn hiệu lực."
                )

            return activation_response(user.email)

        user.passwordHash = generate_password_hash(
            password
        )
        user.status = "ACTIVE"

        mark_token_used(otp_token)
        consume_activation_link(link)

        db.session.commit()

    except Exception:
        db.session.rollback()
        current_app.logger.exception(
            "Lỗi kích hoạt tài khoản khách hàng."
        )

        errors["general"] = (
            "Không thể kích hoạt tài khoản. "
            "Vui lòng thử lại."
        )

        return activation_response("")

    flash(
        "Kích hoạt tài khoản thành công. "
        "Bạn có thể đăng nhập.",
        "success",
    )

    return redirect(url_for("auth.login"))



@auth_bp.post("/customer-activation/resend")
@limiter.limit("5 per minute")
def resend_customer_activation():
    validate_activation_csrf()

    raw_token = request.form.get(
        "token", ""
    ).strip()

    generic_message = (
        "Nếu yêu cầu hợp lệ và chưa vượt giới hạn, "
        "VetMate sẽ gửi mã OTP mới."
    )

    if (
        not raw_token
        or len(raw_token) > 128
        or not raw_token.isascii()
    ):
        flash(generic_message, "success")
        return redirect(
            url_for("auth.customer_activation_expired")
        )

    try:
        link = db.session.execute(
            select(CustomerActivationLink)
            .where(
                CustomerActivationLink.tokenHash
                == hash_activation_token(raw_token)
            )
            .with_for_update()
        ).scalars().first()

        if (
            link is None
            or link.usedAt is not None
            or aware_utc(link.expiresAt) <= utc_now()
        ):
            db.session.rollback()
            return redirect(
                url_for("auth.customer_activation_expired")
            )

        user = db.session.execute(
            select(User)
            .where(User.userID == link.userID)
            .with_for_update()
        ).scalars().first()

        if (
            user is None
            or user.status != "PENDING_VERIFICATION"
            or not user.has_role("PET_OWNER")
        ):
            db.session.rollback()
            return redirect(
                url_for("auth.customer_activation_expired")
            )

        allowed, reason = can_resend_customer_activation(
            user.userID
        )

        if not allowed:
            db.session.rollback()
            flash(generic_message, "success")
            return redirect(
                url_for(
                    "auth.customer_activation",
                    token=raw_token,
                )
            )

        otp, _ = create_otp_token(
            user.userID,
            CUSTOMER_ACTIVATION,
        )

        recipient_email = user.email
        full_name = user.fullName

        db.session.commit()

    except Exception:
        db.session.rollback()
        current_app.logger.exception(
            "Lỗi tạo OTP kích hoạt mới."
        )
        flash(
            "Không thể xử lý yêu cầu lúc này.",
            "error",
        )
        return redirect(
            url_for("auth.customer_activation_expired")
        )

    activation_url = url_for(
        "auth.customer_activation",
        token=raw_token,
        _external=True,
    )

    try:
        send_customer_activation_otp(
            recipient_email=recipient_email,
            full_name=full_name,
            otp=otp,
            activation_url=activation_url,
        )
    except Exception:
        current_app.logger.exception(
            "Lỗi gửi lại OTP kích hoạt."
        )

    flash(generic_message, "success")

    return redirect(
        url_for(
            "auth.customer_activation",
            token=raw_token,
        )
    )

@auth_bp.get("/customer-activation/expired")
def customer_activation_expired():
    response = current_app.make_response(
        render_template(
            "auth/customer_activation_expired.html",
            csrf_token=get_activation_csrf_token(),
        )
    )
    response.headers["Cache-Control"] = "no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    return response



@auth_bp.post("/customer-activation/new-link")
@limiter.limit("3 per hour")
def request_new_activation_link():
    validate_activation_csrf()

    email = request.form.get(
        "email", ""
    ).strip().lower()[:255]

    generic_message = (
        "Yêu cầu đã được tiếp nhận. "
        "Nếu tài khoản đang chờ kích hoạt và đủ điều kiện, "
        "VetMate sẽ gửi liên kết mới. "
        "Nếu đã kích hoạt, vui lòng kiểm tra email "
        "hoặc đăng nhập."
    )

    email_action = None
    email_data = None

    try:
        if is_valid_email(email):
            user = db.session.execute(
                select(User)
                .where(db.func.lower(User.email) == email)
                .with_for_update()
            ).scalars().first()

            if (
                user is not None
                and user.has_role("PET_OWNER")
            ):
                if user.status == "ACTIVE":
                    # Chỉ gửi email hướng dẫn đăng nhập.
                    # Không tạo token hay OTP.
                    email_action = "ALREADY_ACTIVE"
                    email_data = {
                        "recipient_email": user.email,
                        "full_name": user.fullName,
                    }

                elif user.status == "PENDING_VERIFICATION":
                    previous_otp = (
                        VerificationToken.query
                        .filter_by(
                            userID=user.userID,
                            purpose=CUSTOMER_ACTIVATION,
                        )
                        .first()
                    )

                    previous_link = (
                        CustomerActivationLink.query
                        .filter_by(userID=user.userID)
                        .order_by(
                            CustomerActivationLink.createdAt.desc(),
                            CustomerActivationLink.activationLinkID.desc(),
                        )
                        .first()
                    )

                    if previous_otp is not None or previous_link is not None:
                        now = utc_now()

                        can_issue = True

                        if previous_link is not None:
                            last_created = aware_utc(
                                previous_link.createdAt
                            )

                            if (
                                now - last_created
                                < timedelta(seconds=30)
                            ):
                                can_issue = False

                        window_start = (
                            now - timedelta(hours=24)
                        )

                        recent_count = (
                            db.session.query(
                                db.func.count(
                                    CustomerActivationLink.activationLinkID
                                )
                            )
                            .filter(
                                CustomerActivationLink.userID
                                == user.userID,
                                CustomerActivationLink.createdAt
                                >= window_start,
                            )
                            .scalar()
                        ) or 0

                        if recent_count >= 5:
                            can_issue = False

                        otp_allowed, _ = (
                            can_resend_customer_activation(
                                user.userID
                            )
                        )

                        if not otp_allowed:
                            can_issue = False

                        if can_issue:
                            raw_token, _ = (
                                create_activation_link(
                                    user.userID
                                )
                            )

                            otp, _ = create_otp_token(
                                user.userID,
                                CUSTOMER_ACTIVATION,
                            )

                            activation_url = url_for(
                                "auth.customer_activation",
                                token=raw_token,
                                _external=True,
                            )

                            email_action = "ACTIVATION"
                            email_data = {
                                "recipient_email": user.email,
                                "full_name": user.fullName,
                                "otp": otp,
                                "activation_url": activation_url,
                            }

            db.session.commit()

    except Exception:
        db.session.rollback()
        email_action = None
        email_data = None

        current_app.logger.exception(
            "Lỗi yêu cầu gửi liên kết kích hoạt."
        )

    # Gửi email sau khi transaction đã kết thúc.
    if email_action is not None:
        try:
            if email_action == "ALREADY_ACTIVE":
                send_customer_already_active_email(
                    **email_data
                )

            elif email_action == "ACTIVATION":
                send_customer_activation_otp(
                    **email_data
                )

        except Exception:
            current_app.logger.exception(
                "Không thể gửi email phản hồi kích hoạt."
            )

    flash(generic_message, "success")

    return redirect(
        url_for("auth.customer_activation_expired"),
        code=303,
    )

