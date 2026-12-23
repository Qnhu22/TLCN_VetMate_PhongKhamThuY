from datetime import time
from urllib.parse import quote

from flask import current_app, render_template, request, abort
from app.extensions import db
from app.models import Service, ServiceCategory, Veterinarian, ClinicStaff, User, Role, Specialty, VeterinarianSpecialty
from app.service_catalog import service_option
from app import pricing

from app.main import main_bp


@main_bp.app_context_processor
def public_clinic_details():
    """Contact details shared by public pages/footer; no database access."""
    from app.booking.appointment_request_policy import WORK_SESSIONS
    sessions = current_app.config.get("CLINIC_WORK_SESSIONS", WORK_SESSIONS)
    hours = [dict(label="Buổi sáng" if time.fromisoformat(str(begin)).hour < 12 else "Buổi chiều",
        start=time.fromisoformat(str(begin)).strftime("%H:%M"),
        end=time.fromisoformat(str(end)).strftime("%H:%M")) for begin, end in sessions]
    place = "Trường Đại học Công nghệ Kỹ thuật Thành phố Hồ Chí Minh, 01 Võ Văn Ngân, Thủ Đức, Hồ Chí Minh"
    return dict(public_clinic=dict(name="VetMate Veterinary Clinic", email="contact.vetmate@gmail.com",
        address="01 Võ Văn Ngân, phường Thủ Đức, TP. Hồ Chí Minh",
        landmark="Trường Đại học Công nghệ Kỹ thuật TP. Hồ Chí Minh", hours=hours,
        maps_url="https://www.google.com/maps/search/?api=1&query=" + quote(place, safe=""),
        maps_embed="https://maps.google.com/maps?q=" + quote(place, safe="") + "&output=embed"))


@main_bp.get("/")
def home():
    """Hiển thị trang chủ công khai của VetMate."""

    hero_slides = [
        {
            "image": "images/home/hero-01.jpg",
            "position": "center 42%",
            "eyebrow": "Chăm sóc bằng cả trái tim",
            "title": "Nơi tình yêu và sức khỏe thú cưng gặp nhau",
            "description": (
                "VetMate đồng hành cùng bạn trong việc khám bệnh, "
                "tiêm phòng và theo dõi sức khỏe thú cưng."
            ),
        },
        {
            "image": "images/home/hero-02.jpg",
            "position": "center 38%",
            "eyebrow": "Đội ngũ tận tâm",
            "title": "Chăm sóc chuyên nghiệp cho người bạn nhỏ",
            "description": (
                "Dễ dàng lựa chọn dịch vụ, bác sĩ và thời gian khám "
                "phù hợp với nhu cầu của bạn."
            ),
        },
        {
            "image": "images/home/hero-03.jpg",
            "position": "center 45%",
            "eyebrow": "Theo dõi sức khỏe lâu dài",
            "title": "Mỗi thú cưng đều xứng đáng được yêu thương",
            "description": (
                "Lưu trữ hồ sơ sức khỏe, lịch sử điều trị, "
                "lịch tiêm phòng và các mốc chăm sóc quan trọng."
            ),
        },
        {
            "image": "images/home/hero-04.jpg",
            "position": "center 42%",
            "eyebrow": "Chăm sóc toàn diện",
            "title": "An tâm đồng hành cùng phòng khám VetMate",
            "description": (
                "Đặt lịch khám, theo dõi tiêm phòng và mua sắm "
                "sản phẩm chăm sóc thú cưng tại một nơi."
            ),
        },
    ]

    from app.shop.vouchers import cards, viewer
    from app.auth.csrf import get_activation_csrf_token
    from app.shop.catalog import list_products
    from app.shop.routes import image_url, money
    voucher_owner = viewer()
    all_services = catalog()
    all_doctors = doctor_catalog()
    try:
        featured_products = list_products(page="1", in_stock_only=False)["items"][:4]
    except Exception:
        featured_products = []
    return render_template(
        "main/home.html",
        vouchers=cards(voucher_owner)[:6], voucher_owner=voucher_owner, voucher_csrf=get_activation_csrf_token(),
        hero_slides=hero_slides,
        services=all_services[:4],
        doctors=all_doctors[:3],
        featured_products=featured_products,
        total_services=len(all_services),
        total_doctors=len(all_doctors),
        shop_image=image_url,
        shop_money=money,
    )

def catalog():
    rows = db.session.execute(db.select(Service, ServiceCategory.name).join(ServiceCategory).where(
        Service.status == "ACTIVE", ServiceCategory.isActive.is_(True)).order_by(Service.name)).all()
    at = pricing.now()
    return [dict(service_option(s, at), description=s.description, category=category,
                 bookable=s.isBookable and not s.isEmergency and s.requiresVeterinarian,
                 emergency=s.isEmergency) for s, category in rows]


def doctor_catalog():
    rows = db.session.execute(db.select(Veterinarian, User.fullName).join(ClinicStaff, ClinicStaff.staffID == Veterinarian.staffID)
        .join(User, User.userID == ClinicStaff.userID).where(Veterinarian.status == "ACTIVE", ClinicStaff.status == "ACTIVE",
        ClinicStaff.has_job_role("VETERINARIAN"), User.status == "ACTIVE", User.roles.any(db.and_(Role.roleCode == "VETERINARIAN", Role.isActive.is_(True)))).order_by(User.fullName)).all()
    specialties = db.session.execute(db.select(VeterinarianSpecialty.veterinarianID, Specialty.name).join(Specialty).where(Specialty.isActive.is_(True))).all()
    return [dict(id=v.veterinarianID, name=name, bio=v.bio, years=v.yearsExperience,
                 specialties=[label for vid,label in specialties if vid == v.veterinarianID]) for v,name in rows]

@main_bp.get('/services')
def services():
    q = request.args.get('q', '').strip()[:100]
    items = [s for s in catalog() if q.casefold() in (s['name']+' '+s['category']).casefold()]
    return render_template('main/catalog.html', kind='services', items=items, q=q)

@main_bp.get('/doctors')
def doctors():
    q = request.args.get('q', '').strip()[:100]
    items = [d for d in doctor_catalog() if q.casefold() in (d['name']+' '+' '.join(d['specialties'])).casefold()]
    return render_template('main/catalog.html', kind='doctors', items=items, q=q)

@main_bp.get('/about')
def about():
    return render_template('main/info.html', kind='about')

@main_bp.get('/contact')
def contact():
    from app.shop.consultation import consultation_product
    raw = request.args.get('product_id')
    context = consultation_product(raw)
    return render_template('main/contact.html', product_context=context, context_missing=bool(raw and not context))
