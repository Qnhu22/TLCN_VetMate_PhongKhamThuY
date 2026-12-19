import os
from datetime import timedelta
from decimal import Decimal, InvalidOperation

from dotenv import load_dotenv
from flask import Flask, flash, redirect, request, url_for
from werkzeug.exceptions import RequestEntityTooLarge
from werkzeug.middleware.proxy_fix import ProxyFix

from app.extensions import (
    db,
    login_manager,
    mail,
    limiter,
)

load_dotenv()


def _quantity_text(value):
    if value is None:
        return None
    try:
        number = Decimal(str(value))
    except (InvalidOperation, ValueError, TypeError):
        return None
    if not number.is_finite():
        return None
    if number.is_zero():
        return '0'
    # Invalid form input can contain enormous exponents; never expand them.
    if not -18 <= number.adjusted() <= 18:
        return None
    text = format(number, 'f')
    return text.rstrip('0').rstrip('.') if '.' in text else text


def format_quantity(value):
    """6.000 -> 6; 6000 -> 6000; 6.500 -> 6,5 for readable text."""
    text = _quantity_text(value)
    return text.replace('.', ',') if text is not None else '—'


def quantity_input(value):
    """Keep HTML numeric attributes dot-decimal; preserve rejected form input."""
    text = _quantity_text(value)
    return text if text is not None else ('' if value is None else str(value))


def create_app() -> Flask:
    """Khởi tạo ứng dụng VetMate."""

    load_dotenv()

    app = Flask(__name__)
    app.wsgi_app = ProxyFix(app.wsgi_app, x_for=1, x_proto=1, x_host=1)
    app.add_template_filter(format_quantity, 'quantity')
    app.add_template_filter(quantity_input, 'quantity_input')

    app.config["SECRET_KEY"] = os.getenv(
        "SECRET_KEY",
        "vetmate-development-secret-key",
    )

    db_url = os.getenv("DATABASE_URL")
    if db_url:
        if db_url.startswith("postgres://"):
            db_url = "postgresql+psycopg://" + db_url[len("postgres://"):]
        elif db_url.startswith("postgresql://"):
            db_url = "postgresql+psycopg://" + db_url[len("postgresql://"):]

    app.config["SQLALCHEMY_DATABASE_URI"] = db_url

    app.config["SQLALCHEMY_TRACK_MODIFICATIONS"] = False
    app.config["PUBLIC_BASE_URL"] = os.getenv("PUBLIC_BASE_URL", "http://127.0.0.1:5000").rstrip('/')
    app.config["SERVICE_PRICING_ENABLED"] = os.getenv("SERVICE_PRICING_ENABLED", "true").lower() == "true"
    
    app.config["MAX_CONTENT_LENGTH"] = (
    6 * 1024 * 1024
)
    
    app.config["SESSION_COOKIE_HTTPONLY"] = True
    app.config["SESSION_COOKIE_SAMESITE"] = "Lax"

    app.config["SESSION_COOKIE_SECURE"] = (
        os.getenv("SESSION_COOKIE_SECURE", "false").lower()
        == "true"
    )

    app.config["REMEMBER_COOKIE_DURATION"] = timedelta(days=30)
    app.config["REMEMBER_COOKIE_HTTPONLY"] = True
    app.config["REMEMBER_COOKIE_SAMESITE"] = "Lax"
    app.config["REMEMBER_COOKIE_SECURE"] = (
        os.getenv(
            "REMEMBER_COOKIE_SECURE",
            os.getenv("SESSION_COOKIE_SECURE", "false"),
        ).lower()
        == "true"
    )
    app.config["REMEMBER_COOKIE_REFRESH_EACH_REQUEST"] = False
    
    @app.errorhandler(RequestEntityTooLarge)
    def handle_large_upload(error):
        if request.path.startswith("/pets/"):
            flash(
                "Ảnh hoặc dữ liệu gửi lên quá lớn. "
                "Vui lòng chọn ảnh dưới 5 MB.",
                "error",
            )
            return redirect(url_for("pets.index")), 303

        return (
            "Dữ liệu gửi lên vượt quá giới hạn cho phép.",
            413,
        )


    db.init_app(app)
    login_manager.init_app(app)

    # Lưu bộ đếm giới hạn yêu cầu trong RAM khi phát triển
    app.config["RATELIMIT_STORAGE_URI"] = "memory://"

    limiter.init_app(app)
    
    app.config["MAIL_SERVER"] = os.getenv(
        "MAIL_SERVER",
        "smtp.gmail.com",
    )

    app.config["MAIL_PORT"] = int(
        os.getenv(
            "MAIL_PORT",
            "587",
        )
    )

    app.config["MAIL_USE_TLS"] = (
        os.getenv(
            "MAIL_USE_TLS",
            "true",
        ).lower()
        == "true"
    )

    app.config["MAIL_USERNAME"] = os.getenv(
        "MAIL_USERNAME"
    )

    app.config["MAIL_PASSWORD"] = os.getenv(
        "MAIL_PASSWORD"
    )

    app.config["MAIL_DEFAULT_SENDER"] = os.getenv(
        "MAIL_DEFAULT_SENDER"
    )
    mail.init_app(app)

    from app.models import User

    @login_manager.user_loader
    def load_user(user_id: str):
        try:
            uid = int(user_id)
        except (TypeError, ValueError):
            return None
        user = db.session.get(User, uid)
        if user is None or not user.is_active:
            return None
        return user

    from app.main import main_bp
    from app.auth import auth_bp
    from app.admin import admin_bp
    from app.account import account_bp
    from app.pets import pets_bp
    from app.receptionist import receptionist_bp
    from app.veterinarian import veterinarian_bp
    from app.booking import booking_bp
    from app.notifications import notifications_bp
    from app.manager import manager_bp
    from app.shop import shop_bp
    from app.shop.sepay import sepay_webhook_bp
    from app.shop.ghn import ghn_webhook_bp

    from app.booking import routes as booking_routes

    app.register_blueprint(main_bp)
    app.register_blueprint(auth_bp)
    app.register_blueprint(admin_bp)
    app.register_blueprint(account_bp)
    app.register_blueprint(pets_bp)
    app.register_blueprint(receptionist_bp)
    app.register_blueprint(veterinarian_bp)
    app.register_blueprint(booking_bp)
    app.register_blueprint(notifications_bp)
    app.register_blueprint(manager_bp)
    app.register_blueprint(shop_bp)
    app.register_blueprint(sepay_webhook_bp)
    app.register_blueprint(ghn_webhook_bp)

    from app.auth.csrf import get_activation_csrf_token
    app.jinja_env.globals["role_csrf_token"] = get_activation_csrf_token

    @app.before_request
    def enforce_working_role():
        from flask_login import current_user, logout_user
        from flask import session, abort
        if not current_user.is_authenticated or request.endpoint in (None, "static", "auth.logout", "manager.logout"):
            return
        if current_user.status not in ("ACTIVE",):
            logout_user()
            session.pop("working_role", None)
            return redirect(url_for("auth.login"))
        if request.blueprint == "auth":
            return
        codes = current_user.assigned_role_codes()
        if len(codes) > 1 and not current_user.working_role():
            if request.method not in ("GET", "HEAD"):
                abort(403)
            return redirect(url_for("auth.choose_working_role"))
        required = {"admin": "SYSTEM_ADMIN", "manager": "CLINIC_MANAGER", "veterinarian": "VETERINARIAN", "receptionist": "RECEPTIONIST"}.get(request.blueprint)
        if required and not current_user.has_role(required):
            abort(403)
        if required == "RECEPTIONIST":
            from app.models import ClinicStaff
            if not ClinicStaff.query.filter_by(userID=current_user.userID, status="ACTIVE").first():
                abort(403, description="Hồ sơ nhân viên chưa hoạt động.")

    from app.notifications.reminders import vaccination_reminders
    app.cli.add_command(vaccination_reminders)

    from app.inventory.stock import prescription_mutation_allowed
    app.config['VET_PRESCRIPTION_MUTATION_CHECK']=prescription_mutation_allowed

    @app.cli.command("expire-shop-payments")
    def expire_shop_payments():
        """Run in a separate terminal; expire unpaid orders every minute."""
        import time
        from app.shop.sepay import expire_unpaid_sepay_orders
        while True:
            try:
                expire_unpaid_sepay_orders()
                from app.shop.pickup import expire_pickups
                expire_pickups()
                from app.shop.return_processing import process_return_deadlines
                process_return_deadlines()
                db.session.commit()
            except Exception:
                db.session.rollback()
                app.logger.exception("Shop payment expiry failed")
            finally:
                db.session.remove()
            time.sleep(60)

    from app.shop.scheduler import start_shop_scheduler
    start_shop_scheduler(app)

    @app.cli.command("expire-returns")
    def expire_returns_cli():
        """One-shot check for 24h return reminders and expired CLINIC returns."""
        from app.shop.return_processing import process_return_deadlines
        res = process_return_deadlines()
        db.session.commit()
        print(f"reminded={res['reminded']} expired={res['expired']}")

    return app
