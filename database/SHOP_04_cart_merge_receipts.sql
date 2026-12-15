BEGIN;
CREATE TABLE IF NOT EXISTS billing."cartMergeReceipts" (
 "mergeID" uuid PRIMARY KEY,
 "ownerID" bigint NOT NULL REFERENCES medical."ownerProfiles"("ownerID") ON DELETE RESTRICT
);
COMMIT;
