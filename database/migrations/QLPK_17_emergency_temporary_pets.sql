-- da chay VetMate: ho so tam cho tiep nhan cap cuu trong gio.
-- Khong tao bang, khong tao tai khoan/email gia, khong sua du lieu ho so cu.
-- Phu thuoc: medical.pets (SQL 04); luong cap cuu dung SQL 06-09, 10 va audit/thong bao da co.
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
COMMENT ON COLUMN medical.pets."isTemporary" IS 'Ho so tam cap cuu: chua doi chieu day du chu nuoi/loai; khong phai tai khoan tam';
COMMENT ON COLUMN medical.pets."temporaryContactName" IS 'Ten nguoi dua thu cung den neu co, chua xac nhan la chu nuoi';
COMMENT ON COLUMN medical.pets."temporaryContactPhone" IS 'So lien he nguoi dua den neu co, khong yeu cau email/OTP de tiep nhan';
COMMIT;
-- Kiem tra sau khi chay:
-- SELECT column_name,is_nullable,column_default FROM information_schema.columns
-- WHERE table_schema='medical' AND table_name='pets'
-- AND column_name IN ('ownerID','speciesID','isTemporary','temporaryContactName','temporaryContactPhone');
