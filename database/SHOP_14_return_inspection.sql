BEGIN;
SELECT pg_advisory_xact_lock(22093,2);
CREATE TABLE IF NOT EXISTS billing."orderReturnInspections" (
 "reservationID" bigint PRIMARY KEY REFERENCES billing."orderStockReservations"("reservationID"),
 good integer NOT NULL CHECK(good>=0), damaged integer NOT NULL CHECK(damaged>=0), missing integer NOT NULL CHECK(missing>=0),
 note text NOT NULL CHECK(length(trim(note)) BETWEEN 1 AND 500),
 "staffID" bigint NOT NULL REFERENCES clinic."clinicStaff"("staffID"), "createdAt" timestamptz NOT NULL DEFAULT now()
);
COMMIT;
