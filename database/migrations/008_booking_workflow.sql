-- Chạy sau: 006_booking.sql, 007_clinic.sql.

BEGIN;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='fkAppointmentsService' AND conrelid='booking."appointments"'::regclass) THEN
  ALTER TABLE booking."appointments" ADD CONSTRAINT "fkAppointmentsService" FOREIGN KEY ("serviceID") REFERENCES clinic."services"("serviceID") ON DELETE RESTRICT;
 END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='fkAppointmentsVeterinarian' AND conrelid='booking."appointments"'::regclass) THEN
  ALTER TABLE booking."appointments" ADD CONSTRAINT "fkAppointmentsVeterinarian" FOREIGN KEY ("veterinarianID") REFERENCES clinic."veterinarians"("veterinarianID") ON DELETE RESTRICT;
 END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='fkAppointmentsConfirmedByStaff' AND conrelid='booking."appointments"'::regclass) THEN
  ALTER TABLE booking."appointments" ADD CONSTRAINT "fkAppointmentsConfirmedByStaff" FOREIGN KEY ("confirmedByStaffID") REFERENCES clinic."clinicStaff"("staffID") ON DELETE SET NULL;
 END IF;
END $$;
CREATE INDEX IF NOT EXISTS "idxAppointmentsService" ON booking."appointments" ("serviceID");
COMMIT;

BEGIN;

ALTER TABLE booking."appointments"
    DROP CONSTRAINT IF EXISTS "ckAppointmentsType";

ALTER TABLE booking."appointments"
    ADD CONSTRAINT "ckAppointmentsType"
    CHECK ("appointmentType" IN ('SCHEDULED', 'WALK_IN', 'EMERGENCY'));

ALTER TABLE booking."appointments"
    ADD COLUMN IF NOT EXISTS "bookingSource" VARCHAR(20);

ALTER TABLE booking."appointments"
    DROP CONSTRAINT IF EXISTS "ckAppointmentsBookingSource";

ALTER TABLE booking."appointments"
    ADD CONSTRAINT "ckAppointmentsBookingSource"
    CHECK ("bookingSource" IS NULL OR
           "bookingSource" IN ('ONLINE', 'RECEPTION', 'PHONE'));

ALTER TABLE booking."appointments"
    DROP CONSTRAINT IF EXISTS "ckAppointmentsWalkInSource";

ALTER TABLE booking."appointments"
    ADD CONSTRAINT "ckAppointmentsWalkInSource"
    CHECK (
        "appointmentType" = 'SCHEDULED'
        OR "bookingSource" IS NULL
        OR "bookingSource" = 'RECEPTION'
    );

CREATE INDEX IF NOT EXISTS "idxAppointmentsTypeDate"
    ON booking."appointments" ("appointmentType", "scheduledDate");

CREATE INDEX IF NOT EXISTS "idxAppointmentsBookingSource"
    ON booking."appointments" ("bookingSource");

COMMIT;
