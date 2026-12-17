-- Chạy sau: 004_pet_profiles.sql, 008_booking_workflow.sql, 009_medical_visits.sql, 014_notifications.sql, 015_audit_log.sql.

BEGIN;
ALTER TABLE medical.pets
    ADD COLUMN IF NOT EXISTS "isTemporary" BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS "temporaryContactName" VARCHAR(150),
    ADD COLUMN IF NOT EXISTS "temporaryContactPhone" VARCHAR(30);
ALTER TABLE medical.pets ALTER COLUMN "ownerID" DROP NOT NULL;
ALTER TABLE medical.pets ALTER COLUMN "speciesID" DROP NOT NULL;
DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='medical.pets'::regclass AND conname='ckPetsCompleteIdentity') THEN
        ALTER TABLE medical.pets ADD CONSTRAINT "ckPetsCompleteIdentity"
            CHECK ("isTemporary" OR ("ownerID" IS NOT NULL AND "speciesID" IS NOT NULL));
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='medical.pets'::regclass AND conname='ckPetsBreedNeedsSpecies') THEN
        ALTER TABLE medical.pets ADD CONSTRAINT "ckPetsBreedNeedsSpecies"
            CHECK ("breedID" IS NULL OR "speciesID" IS NOT NULL);
    END IF;
END $$;

COMMIT;
