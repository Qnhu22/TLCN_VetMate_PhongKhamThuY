"""Shared price reader and immutable execution snapshots; no independent commit."""
from datetime import datetime, timezone
from decimal import Decimal, InvalidOperation

from flask import abort, current_app
from sqlalchemy import inspect

from app.extensions import db
from app.models.clinic import Service
from app.models.pricing import PerformedService, ServicePrice


def enabled():
    return current_app.config.get("SERVICE_PRICING_ENABLED", True)


def now():
    return datetime.now(timezone.utc)


def aware(value):
    return value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value.astimezone(timezone.utc)


def require_prices(snapshots=False):
    inspector = inspect(db.session.connection())
    for model in (ServicePrice, PerformedService) if snapshots else (ServicePrice,):
        table = model.__table__
        if (not inspector.has_table(table.name, schema=table.schema)
                or not set(table.columns.keys()) <= {c["name"] for c in inspector.get_columns(table.name, schema=table.schema)}):
            abort(503, description="Chưa có dữ liệu giá/snapshot. Người phụ trách chạy database/migrations/QLPK_05_service_pricing.sql.")


def money(raw):
    try:
        if len(str(raw)) > 40:
            raise ValueError
        value = Decimal(str(raw))
        if not value.is_finite() or not 0 <= value <= Decimal("999999999999.99") or value != value.quantize(Decimal(".01")):
            raise ValueError
        return value
    except (ValueError, InvalidOperation):
        raise ValueError("Giá phải không âm, tối đa 12 chữ số nguyên và 2 chữ số thập phân.")


def price_at(service_id, at):
    require_prices()
    at = aware(at)
    rows = list(db.session.scalars(db.select(ServicePrice).where(ServicePrice.serviceID == service_id,
        ServicePrice.isCancelled.is_(False), ServicePrice.effectiveFrom <= at,
        db.or_(ServicePrice.effectiveTo.is_(None), ServicePrice.effectiveTo > at))))
    if len(rows) != 1:
        raise ValueError("Dịch vụ chưa có đúng một mức giá tại thời điểm đã chọn. Cần quản lý kiểm tra bảng giá.")
    return rows[0]


def quoted_price(service, at=None):
    if not enabled():  # Explicit legacy test/transition mode; never an automatic fallback.
        return service.price
    return price_at(service.serviceID, at or now()).price


def capture(visit_id, service_id, staff_id, at=None, diagnostic_order_id=None):
    if not enabled():
        return None
    require_prices(snapshots=True)
    source_type = "DIAGNOSTIC" if diagnostic_order_id is not None else "PRIMARY"
    source_id = diagnostic_order_id if diagnostic_order_id is not None else visit_id
    service = db.session.scalar(db.select(Service).where(Service.serviceID == service_id)
        .with_for_update(of=Service).execution_options(populate_existing=True))
    if service is None:
        abort(409, description="Không tìm thấy dịch vụ để chốt giá.")
    at = at or now()  # taken after the service lock, synchronized with price writers
    existing = db.session.scalar(db.select(PerformedService).where(
        PerformedService.sourceType == source_type, PerformedService.sourceID == source_id))
    if existing:
        if existing.visitID != visit_id or existing.serviceID != service_id:
            abort(409, description="Nguồn thực hiện không khớp snapshot đã có.")
        return existing
    try:
        price = price_at(service_id, at)
    except ValueError as exc:
        abort(409, description=str(exc))
    event = PerformedService(visitID=visit_id, serviceID=service_id,
        diagnosticOrderID=diagnostic_order_id, sourceType=source_type, sourceID=source_id,
        performedAt=at, servicePriceID=price.servicePriceID, unitPriceSnapshot=price.price,
        quantity=1, performedByStaffID=staff_id)
    db.session.add(event)
    db.session.flush()
    return event
