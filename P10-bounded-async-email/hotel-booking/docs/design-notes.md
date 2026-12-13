# Design notes: hotel booking app

My notes from each practice. P03–P08 are kept short here; the full versions are in those folders.

# P03 design notes

## Prediction
I predicted Nora R7 14–16 Nov: Accepted R102, because she arrives the day Maya leaves (half-open
stays). That is what the demo printed.

## Where the methods live
BookingService decides; Reservation knows whether it blocks a room and how to cancel itself;
DateRange knows whether two stays overlap.

# P04 design notes

## Before / After
The one big file became BookingService, the store promise, the sender promise and the data classes.
8 tests green before and after. I added SMS without editing BookingService (S5).

# P05 design notes

I split the hotel into four contexts (Rooms, Reservations, Payments, Notifications) in
docs/contexts.md. Reservations owns the booking rule and only announces ReservationConfirmed to
Notifications.

# P06 design notes

## Architecture rules
1. Reservations uses only the public contracts of other modules.
2. Rooms does not depend on any other module.
3. Payments and Notifications do not depend on Reservations.

## Broken on purpose
I added `import 'package:hotel_booking/notifications/src/email.dart';` to booking.dart. Rule 1
failed and named lib/reservations/src/booking.dart; when I removed it all checks were green again.

# P07 design notes

## API decisions
- Free rooms come in text order of the room number (R10 before R7); `after` compares text too.
- Clients compare `title`; `detail` is a sentence for people and may change.
- The room type is catalog data from the rooms table, not a fixed list.

## API tests
- GET search 12–14 Nov → 200 with R7 and R8.
- POST Maya R7 12–14 → 201 R101; POST Omar R7 13–15 → 409 Unavailable.
- POST with checkOut = checkIn → 400 InvalidDates as problem+json.
- DELETE R101 twice → 204, then 404 NotFound.

## After
15 green checks; the seven requests of docs/api-check.md answer as expected; Maya's booking
survives a restart.

# P08 design notes

## Cache rule
Booking never reads the cache.

## After
17 green checks; 2,000 → 2 database queries for 1,000 searches; the stale result seen and fixed
by raising availability:version after every 201/204 (docs/cache-experiment.md).

# P09 design notes

## The bug
Every check passes and the app is still wrong: the check (`SELECT count(*)`) and the save
(`INSERT`) are two statements, and a second request fits between them. `HOTEL_SLOW_STEP=1` only
widens the gap so the race happens on every run; it does not create it.

## The id race
Reservation ids now come from `nextval('reservation_ids')`, not from counting rows. Counting gave
both requests R101, so the second INSERT would have failed on the primary key — the wrong error for
the wrong reason. The sequence never repeats and never rolls back (a refused booking uses a number).

## The four repairs (and SERIALIZABLE as a fifth)
- In-process lock: the list store's save checks and adds with no `await` in between, so in Dart it
  needs no real lock. For the PostgreSQL path (`HOTEL_REPAIR=in-process-lock`) an async lock per
  room is needed, because the request awaits the database. It fails with two instances.
- FOR UPDATE on a guard row: works, the loser waits (0.92 s measured).
- Optimistic version: works, nobody waits, the loser redoes its work; needs a retry limit (3).
- Exclusion constraint: works for every code path; kept (ADR-003).
- SERIALIZABLE with retry on 40001/40P01: works; every transaction must be retry-safe.

## How each repair is demonstrated
(In the P09 folder only. This P10 copy starts from the slides' P09 end state, without `HOTEL_REPAIR`.)
The slides try Steps 3–6 by hand in psql and keep only Step 7 in the code. I wanted to see every
repair fail or hold in the real app, so each one can be switched on with `HOTEL_REPAIR`, and
`tool/compare_repairs.dart` and `dart test integration_test` race each one over HTTP. The default
is `constraint`, the slides' end state. `BookingService.reserve` keeps the slides' check → slow
step → id → save → notify order; the only change is that the check and the save run inside
`store.guardBooking(room, ...)`.

## After
19 green checks; `--race` says "Only one guest has R7."; the race tool against one and against two
instances gives one 201 and one 409; psql shows exactly one Confirmed row; a direct INSERT is refused
with 23P01 (docs/interleaving.md, docs/adr-003-booking-concurrency.md).

# P10 design notes

## Six shapes for the confirmation email
I went through the six shapes from the slides and asked of each one what it would mean for this
one email:
- Actor: rejected, because it would serialise bookings per room and move the booking rule out of
  the database (ADR-003 keeps it there).
- Reactive pipeline: rejected, because there is only one stage.
- Fork–join: rejected, because the email is not part of the booking and nobody waits for it.
- Structured concurrency: rejected, because the email has to outlive the request that caused it.
- Software transactional memory: rejected, because there is no shared state to compose. The queue
  is the only shared thing.
- Kept: a bounded queue with one worker and counted rejections. The request does not own this work,
  there is one stage, and it needs a limit.
- What it still cannot do: survive the process dying. Whatever is queued is lost and nothing
  records it. The transactional outbox in P17 is meant to fix that.

## Measured (docs/queue-trace.md)
- Email inside the request: one booking 1.08 s, 30 bookings 30.6 s.
- With the queue: about 7 ms per booking. 30 bookings in 0.3 s, with 11 accepted and 19 rejected,
  and every booking 201. The part I had to think about: 19 guests got their room but no email,
  and only GET /stats shows it.
- Unbounded (capacity 10000): 29 jobs in memory after the burst.
- Ctrl+C (SIGINT): drained 7 jobs, and "Nobody was owed an email". Without the drain, 7 were left
  queued and lost.

## Measurement switches
- `HOTEL_EMAIL_QUEUE=off` puts the email back inside the request, for the "before" measurement.
- `HOTEL_DRAIN=0` stops without draining, for the Step 6 comparison.
- SIGTERM (what a normal deploy sends) is handled the same way as SIGINT, so it drains the queue too.
