-- da chay VetMate | 11_booking_preferred_veterinarian.sql
-- Bo sung bac si mong muon cua chu nuoi.
-- Chay sau cac file SQL tu 01 den 10.
-- Co the chay lai ma khong tao trung cot va constraint.

BEGIN;

ALTER TABLE booking."appointments"
ADD COLUMN IF NOT EXISTS "preferredVeterinarianID" BIGINT;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'fkAppointmentsPreferredVeterinarian'
          AND conrelid = 'booking."appointments"'::regclass
    ) THEN

        ALTER TABLE booking."appointments"
        ADD CONSTRAINT "fkAppointmentsPreferredVeterinarian"
        FOREIGN KEY ("preferredVeterinarianID")
        REFERENCES clinic."veterinarians" ("veterinarianID")
        ON DELETE RESTRICT;

    END IF;
END $$;

COMMIT;