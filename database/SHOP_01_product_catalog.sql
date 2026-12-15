-- VetMate Phase 9.2.1. Run after SQL 04, 21 and QLPK_12/14.
-- Additive migration only. No seed, stock changes or price changes.
BEGIN;
SET LOCAL lock_timeout = '10s';
DO $$ BEGIN
 IF to_regclass('inventory.products') IS NULL OR to_regclass('inventory."medicineProfiles"') IS NULL OR to_regclass('medical.species') IS NULL THEN
  RAISE EXCEPTION 'Missing existing catalog or species tables';
 END IF;
END $$;
ALTER TABLE inventory.products
 ADD COLUMN "brand" varchar(150),
 ADD COLUMN "manufacturer" varchar(200),
 ADD COLUMN "countryOfOrigin" varchar(100),
 ADD COLUMN "imageUrl" varchar(500),
 ADD COLUMN "packageSize" varchar(150),
 ADD COLUMN "usageInstructions" text,
 ADD COLUMN "storageInstructions" text,
 ADD COLUMN "isPublished" boolean NOT NULL DEFAULT false,
 ADD COLUMN "onlineSalePolicy" varchar(30) NOT NULL DEFAULT 'NOT_AVAILABLE',
 ADD COLUMN "isShippable" boolean NOT NULL DEFAULT false,
 ADD CONSTRAINT "ckShopOnlineSalePolicy" CHECK ("onlineSalePolicy" IN ('NOT_AVAILABLE','DIRECT','CONSULTATION_REQUIRED','PRESCRIPTION_REQUIRED')),
 ADD CONSTRAINT "ckShopShippingPolicy" CHECK (NOT "isShippable" OR "onlineSalePolicy" <> 'NOT_AVAILABLE');
ALTER TABLE inventory."medicineProfiles"
 ADD COLUMN "indications" text,
 ADD COLUMN "contraindications" text,
 ADD COLUMN "sideEffects" text,
 ADD COLUMN "drugInteractions" text,
 ADD COLUMN "precautions" text,
 ADD COLUMN "dosageInstructions" text,
 ADD COLUMN "administrationRoute" varchar(100),
 ADD COLUMN "registrationNumber" varchar(100),
 ADD COLUMN "referenceSource" text;
CREATE TABLE inventory."productSpecies" (
 "productID" bigint NOT NULL REFERENCES inventory.products("productID") ON DELETE RESTRICT,
 "speciesID" bigint NOT NULL REFERENCES medical.species("speciesID") ON DELETE RESTRICT,
 PRIMARY KEY ("productID", "speciesID")
);
CREATE INDEX "idxShopProductSpeciesSpecies" ON inventory."productSpecies" ("speciesID", "productID");
COMMENT ON COLUMN inventory.products."isPublished" IS 'Catalog visibility only; application must also check active product/category.';
COMMENT ON COLUMN inventory.products."onlineSalePolicy" IS 'Requested online policy; never overrides isSellable or medicineProfiles.requiresPrescription. Medicine checkout remains disabled until clinical and legal checks are implemented.';
COMMENT ON COLUMN inventory.products."isShippable" IS 'Shipping eligibility flag, not authorization to dispense medicine.';
COMMENT ON TABLE inventory."productSpecies" IS 'Explicit species suitability; no rows means unspecified, not safe for all species.';
COMMENT ON COLUMN inventory."medicineProfiles"."referenceSource" IS 'Verified product-specific professional source; NULL means not recorded.';
COMMIT;
-- Read-only verification. Existing products must remain unpublished on first run.
SELECT current_database() AS database_name;
SELECT count(*) AS total_products, count(*) FILTER (WHERE "isPublished") AS published_products,
 count(*) FILTER (WHERE "onlineSalePolicy" <> 'NOT_AVAILABLE') AS online_enabled,
 count(*) FILTER (WHERE "isShippable") AS shippable_products FROM inventory.products;
SELECT table_name, column_name, data_type, is_nullable, column_default
FROM information_schema.columns WHERE table_schema='inventory'
AND table_name IN ('products','medicineProfiles','productSpecies') ORDER BY table_name, ordinal_position;
