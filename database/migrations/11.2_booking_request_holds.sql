--da chay  VetMate 6.7.1
-- Run after 11.1_booking_appointment_requests.sql

BEGIN;

ALTER TABLE booking."appointmentRequests"
ADD COLUMN "holdUntil" TIMESTAMPTZ;

ALTER TABLE booking."appointmentRequests"
ADD CONSTRAINT "ckRequestsHoldUntil"
CHECK (
    "holdUntil" IS NULL
    OR (
        "requestType" IN (
            'RESCHEDULE',
            'CHANGE_PROPOSAL'
        )
        AND "expiresAt" IS NOT NULL
        AND "holdUntil" > "createdAt"
        AND "holdUntil" <= "expiresAt"
    )
);

CREATE INDEX "idxRequestsActiveHold"
ON booking."appointmentRequests" (
    "holdUntil"
)
WHERE "status" = 'PENDING'
AND "holdUntil" IS NOT NULL;

COMMIT;