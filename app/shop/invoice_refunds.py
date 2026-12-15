"""Observe outgoing transfers; beneficiary verification remains a staff action."""
import re
from decimal import Decimal, InvalidOperation
from sqlalchemy import text
from app.extensions import db

def observe_invoice_outgoing(raw, source_account):
    if not source_account or str(raw.get('accountNumber','')).strip() != source_account:
        return {'matched': False}
    refs = re.findall(r'(?<![A-Z0-9])HOAN (?:HD[0-9]+ DC[0-9]+|(?:THUA )?DS[0-9]+ HD[0-9]+)(?![A-Z0-9])', str(raw.get('content','')).upper())
    if len(refs) != 1:
        return {'matched': False}
    try:
        amount = Decimal(str(raw.get('transferAmount')))
        tx = int(raw['id'])
        if not amount.is_finite() or amount <= 0 or tx <= 0:
            return {'matched': False}
    except (InvalidOperation, ValueError, TypeError, KeyError):
        return {'matched': False}
    reference = str(raw.get('referenceCode') or '').strip()
    if len(reference) > 120:
        return {'matched': False}
    row = db.session.execute(text("""UPDATE billing."invoiceRefunds" r SET status='OBSERVED', "outTxId"=:tx, "observedAt"=now(), "bankReference"=NULLIF(:reference,''), "updatedAt"=now()
      FROM billing."invoiceAdjustments" a WHERE a."adjustmentID"=r."adjustmentID" AND a."refundStatus"='NEED_REFUND' AND a."returnStatus"='COMPLETED'
      AND r.status='PENDING' AND r.method='BANK_TRANSFER' AND r.ref=:ref AND r.amount=:amount AND r."outTxId" IS NULL
      AND NOT EXISTS (SELECT 1 FROM billing."invoiceRefunds" x WHERE x."outTxId"=:tx OR (x."bankReference"=:reference AND :reference<>''))
      AND NOT EXISTS (SELECT 1 FROM billing."orderRefunds" x WHERE x."outTxId"=:tx OR (x."bankReference"=:reference AND :reference<>''))
      AND NOT EXISTS (SELECT 1 FROM billing."shopReturnRefunds" x WHERE x."outTxId"=:tx OR (x."bankReference"=:reference AND :reference<>''))
      RETURNING r."adjustmentID" """), dict(tx=tx, reference=reference, ref=refs[0], amount=amount)).first()
    if row:
        db.session.execute(text("""INSERT INTO billing."invoiceAdjustmentEvents" ("adjustmentID","eventType",message) VALUES (:aid,'REFUND_OBSERVED','SePay đã ghi nhận tiền ra. Kiểm tra tài khoản nhận trước khi xác nhận hoàn tiền.')"""), {'aid':row[0]})
    return {'matched':bool(row), 'review_required':bool(row)}
