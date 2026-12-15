
from flask import Blueprint

receptionist_bp = Blueprint(
    "receptionist",
    __name__,
    url_prefix="/receptionist",
)

from app.receptionist import routes

from app.receptionist import shop_orders

from app.shop import return_requests

from app.receptionist import billing
from app.receptionist import emergency
