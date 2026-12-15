BEGIN;
ALTER TABLE inventory.products ADD COLUMN "isFeatured" boolean NOT NULL DEFAULT false;
CREATE TABLE billing."wishlistItems" (
 "ownerID" bigint NOT NULL REFERENCES medical."ownerProfiles"("ownerID") ON DELETE RESTRICT,
 "productID" bigint NOT NULL REFERENCES inventory.products("productID") ON DELETE RESTRICT,
 "createdAt" timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY ("ownerID","productID")
);
COMMIT;
