from flask import Blueprint

manager_bp = Blueprint("manager", __name__, url_prefix="/manager")

from app.manager import routes
from app.manager import staff_routes
from app.manager import service_routes
from app.manager import schedule_routes
from app.manager import leave_routes
from app.manager import inventory_routes
from app.manager import stock_routes

from app.manager import report_routes
from app.manager import voucher_routes

from app.manager import shop_order_routes
