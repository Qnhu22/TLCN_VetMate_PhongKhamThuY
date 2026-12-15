"""Conservative fee policy: mixed clinic/customer causes are clinic-paid."""
from decimal import Decimal
from app.shop.return_voucher import net_value, net_shipping
CLINIC = {"DEFECT", "EXPIRED", "WRONG", "DESCRIPTION", "CLINIC_SHORTAGE"}
OWNER = {"OWNER_ELIGIBLE", "OWNER_DAMAGED", "MISSING"}

def fee_policy(order, ret, purchased, inspected, refund_qty):
    rows = {int(i["productID"]): i for i in inspected}
    def clinic_only(i):
        cause = i.get("actualCause")
        if cause not in CLINIC: return False
        if cause == "WRONG" and int(i.get("receivedQuantity") or 0) > int(i.get("wrongTotalQty") or 0):
            return i.get("correctCause") in CLINIC
        return True
    full = bool(purchased) and all(int(refund_qty.get(int(i["productID"]), 0)) == int(i["quantity"]) and int(i["productID"]) in rows and clinic_only(rows[int(i["productID"])]) for i in purchased)
    original = net_shipping(order) if order.get("deliveryMethod") == "DELIVERY" and full else Decimal(0)
    fee = Decimal(str(ret.get("shippingFee") or 0)) if ret.get("method") == "SHIP" else Decimal(0)
    # Never introduce a customer charge without prior consent. Mixed or unknown causes default to clinic.
    owner_only = bool(rows) and all(i.get("actualCause") in OWNER and not i.get("clinicShortageQty") for i in rows.values())
    payer = "OWNER" if fee and owner_only and ret.get("feePayer") == "OWNER" and ret.get("feeConsent") else "CLINIC"
    goods = sum((net_value(i, int(refund_qty.get(pid, 0))) for pid,i in rows.items()), Decimal(0))
    return dict(original_refund=original, return_fee=fee, payer=payer, deduction=min(fee, goods) if payer == "OWNER" else Decimal(0))
