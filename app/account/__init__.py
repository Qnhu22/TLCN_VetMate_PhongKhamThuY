
from flask import Blueprint

account_bp = Blueprint(
    "account",
    __name__,
    url_prefix="/account",
)

from app.account import routes

from app.account import invoices
