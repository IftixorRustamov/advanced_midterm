# ADR-003: Protect the booking rule in the database

> From P09, unchanged. The measurements below were made in the P09 folder
> (`../../P09-protect-the-last-seat/hotel-booking`, PostgreSQL on 5439, the app on 8009 and a second
> instance on 8010). `HOTEL_REPAIR`, `tool/compare_repairs.dart`, `tool/two_sessions.dart`,
> `db/repairs.sql` and `integration_test/` live only in that folder. This P10 copy keeps the slides'
> end state of P09: the exclusion constraint `reservations_no_overlap`, with 23P01 mapped to 409.
> Re-checked here on 2026-12-13 against this folder's app on 8010 with `HOTEL_SLOW_STEP=1 dart run tool/race_http.dart`:
> Maya 201 Created, Omar 409 Conflict, "Confirmed reservations for R7 on 12-14 Nov: 1".


- Status: accepted
- Date: 2026-12-13
- Supersedes: nothing. Extends ADR-001 (the modular monolith) and ADR-002 (the cache).

## Context

The booking rule is: a room never has two Confirmed reservations covering the same night. Until
now that rule lived only in `BookingService.reserve`, which checks for an overlap and then saves.
With one request at a time it holds. With two requests at the same moment it does not: both read
"no clash", both insert, and the room is double-booked. `tool/race_http.dart` reproduces it on
every run with `HOTEL_SLOW_STEP=1`, against one instance and against two, and
`docs/interleaving.md` has the statement-by-statement trace.

The anomaly is write skew, so Repeatable Read does not stop it, and `SELECT ... FOR UPDATE` on the
reservations themselves does not stop it either: at check time there is no overlapping row to lock.

## Decision

Enforce the rule in PostgreSQL with an exclusion constraint:

```sql
CREATE EXTENSION IF NOT EXISTS btree_gist;

ALTER TABLE reservations
    ADD CONSTRAINT reservations_no_overlap
    EXCLUDE USING gist (
        room WITH =,
        daterange(check_in, check_out, '[)') WITH &&
    ) WHERE (status = 'Confirmed');
```

Keep the existing pre-check in `BookingService.reserve`. The pre-check answers the ordinary case
with a readable `409 Unavailable`; the constraint is what makes the rule true. When the constraint
fires (SQLSTATE 23P01 on `reservations_no_overlap`), the Reservations module turns the violation
into `OverlapRejected` and `BookingService` answers the same `Unavailable`, so a guest never sees a
database error. Any other database error (a duplicate id is 23505) is left alone.

`HOTEL_REPAIR=constraint` is the default; the other values exist only so the rejected repairs
below can be re-measured (`tool/compare_repairs.dart`).

## Alternatives considered

All four were built and raced in the real app (`docs/interleaving.md`, "Every repair in the real
app").

**An in-process lock.** A lock per room around check-then-save. Correct with one instance and
worthless with two: a second process has its own lock and neither waits for the other. Measured:
one instance 201/409; two instances 201/201 and two Confirmed rows; in the 100-pair burst across two
instances, 11 of 100 nights double-booked. Rejected: `docs/capacity.md` already assumes we can add
instances.

**`SELECT ... FOR UPDATE` on a guard row.** One row per room in a `room_booking_guard` table,
locked at the start of every booking. Correct, and it is the repair to reach for when the rule is
too complicated for a constraint. Measured cost: the loser waited 0.92 s at its `FOR UPDATE` for a
room it was never going to get, and the 100-pair burst took 0.92 s against 0.28 s with the
constraint, because every booking of a room queues behind the one in front. Rejected because it
serialises every booking for a room, holds the lock until commit, and needs a guard row to exist
for every room forever — including rooms added later.

**Optimistic version checking.** The same guard row with a `version` column, updated with the old
version in the `WHERE`; no match means someone else booked first, so roll back and redo. Correct,
and better than a lock when clashes are rare: nobody waited, the loser did its work twice.
Rejected because it costs more code in every write path, still leaves the rule enforceable only by
code that remembers to do it, and under the 100-pair burst 56 of 200 bookings gave up after the
3-attempt retry limit (one version per room makes different nights conflict).

**Serializable isolation.** Correct, and it needs no schema change at all: the loser failed with
40001, was retried and answered 409. Rejected for now because every transaction in the app would
have to handle serialization failures and retry, and under the 100-pair burst 137 of 200 bookings
still failed after 3 attempts (no index, so the predicate lock covers the whole table). Worth
revisiting if we find a second write-skew rule.

## Consequences

- The rule is now true no matter which code path writes a reservation, including a `psql` session
  (a direct INSERT was refused with `conflicting key value violates exclusion constraint
  "reservations_no_overlap"`) and any future endpoint or background job.
- A booking can now fail with a constraint violation that the app must catch and map to `409`.
  That mapping, and the rule itself, are covered by the two P09 tests (19 green checks).
- The constraint only covers a rule that lives inside the `reservations` table. A rule that spans
  tables needs one of the rejected alternatives.
- Writing a reservation now also maintains a GiST index, so writes are slightly more expensive. At
  the capacity in `docs/capacity.md` (3.33 searches a second, a booking every few seconds) this does
  not matter; the 100-pair burst was the fastest of all the repairs (0.28 s).
- `db/init.sql` and the running database must both be changed, because `init.sql` runs only when
  the database is created.
- The constraint cannot be added while any room already has two overlapping Confirmed
  reservations. Turning it on means finding and fixing the rows that already break the rule — we
  had to cancel R102 before the `ALTER TABLE` would run. Any future constraint on live data will
  need the same step.
- Reservation ids now come from the sequence `reservation_ids`, which never repeats and never rolls
  back: a refused booking uses up a number (Omar's refused booking consumed R102).

## When to revisit

- When a second rule needs protecting that does not fit in one table.
- When bookings become frequent enough for the GiST index writes to show up in a measurement.
- When the app starts writing reservations from more than one service, at which point the
  constraint stops being an optimisation and becomes the only thing holding the rule.
