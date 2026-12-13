-- db/repairs.sql: the SQL of P09 Steps 5 to 7 that is NOT part of db/init.sql.
-- Run it by hand, a block at a time, in:  docker compose exec db psql -U hotel -d hotel
-- (tool/compare_repairs.dart runs the same statements for you around each repair it races.)

-- P09 Step 5: one row per room for the Reservations module to lock.
-- Reservations owns this table, so the module boundary of L03 still holds: Reservations never
-- writes the rooms table, which belongs to Rooms. Steps 5 and 6 (for-update, optimistic) need it.
CREATE TABLE IF NOT EXISTS room_booking_guard (
    room    text PRIMARY KEY,
    version integer NOT NULL DEFAULT 0
);
INSERT INTO room_booking_guard (room) VALUES ('R7'), ('R8') ON CONFLICT (room) DO NOTHING;

-- To race the other repairs on their own, the exclusion constraint has to be off:
--   ALTER TABLE reservations DROP CONSTRAINT IF EXISTS reservations_no_overlap;
--
-- P09 Step 7.2 and 7.3: clean up the rows that already break the rule, then switch it on again.
--   UPDATE reservations SET status = 'Cancelled' WHERE id = 'R102';
--   ALTER TABLE reservations
--       ADD CONSTRAINT reservations_no_overlap
--       EXCLUDE USING gist (
--           room WITH =,
--           daterange(check_in, check_out, '[)') WITH &&
--       ) WHERE (status = 'Confirmed');
--
-- And at the end of Step 7 the guard row is no longer needed:
--   DROP TABLE room_booking_guard;
