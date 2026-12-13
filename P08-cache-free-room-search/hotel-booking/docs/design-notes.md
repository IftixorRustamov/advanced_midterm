# Design notes: hotel booking app

My notes from each practice so far. The P03–P06 sections are short: they cover the console version
of the app that this folder grew from.

# P03 design notes

## Why design before code
The rule "no two Confirmed stays share a night" touches search, booking and cancelling. When I drew the
classes first I saw that one class (BookingService) has to own it; otherwise I would have ended up
checking it in three places.

## Where the methods live
BookingService: findFreeRooms, reserve, cancel. Reservation: blocks(room, stay), cancel().
DateRange: isValid(), overlaps(other). ReservationStore: hasOverlap, save, find.

## The race
Two requests that both check before either saves can both be Accepted for R7 (`--race`). I did not fix
it yet.

# P04 design notes

## Proof
Tests: 8 green. Demo: the same nine lines. Race: still double-booked. That is what I expected, because
a refactoring changes the structure, not the behaviour.

# P06 design notes

## Before
Tests: 8 green. Demo: the nine lines from P04. Race: "Double booking!".

## Modules
| Module | Public contract | Internal code |
|---|---|---|
| Rooms | Room, RoomCatalog | InMemoryRoomCatalog |
| Reservations | BookingService, BookingResult, Reservation, DateRange, Guest, ReservationStatus, ReservationStore | InMemoryReservationStore |
| Payments | PaymentStatus, PaymentService | SimulatedPaymentService |
| Notifications | Confirmation, NotificationSender | EmailNotificationSender, SmsNotificationSender |

## Architecture rules
1. Reservations uses only the public contracts of other modules.
2. Rooms does not depend on any other module.
3. Payments and Notifications do not depend on Reservations.

## Broken on purpose
I added `import 'package:hotel_booking/notifications/src/email.dart';` to booking.dart, and rule 1 failed with
"lib/reservations/src/booking.dart imports package:hotel_booking/notifications/src/email.dart".

## After
Tests: 11 green (8 + 3 border checks). Demo: the same nine lines. Race: still double-books.

# P07 design notes

## API decisions
- Order of the free rooms: text order of the room number, so "R10" comes before "R7"; `after` compares
  text the same way, so every client can page with `next` without knowing how room numbers are built.
- Which key a client compares: `title` (Unavailable, InvalidDates, UnknownRoom, InvalidRequest, NotFound).
  `detail` is a sentence for people and may change wording at any time.
- Room type is not a fixed list in the contract: it is catalog data from the rooms table (Standard, Deluxe,
  …), so a new type needs a new row, not a new API version.
- Port: the course uses 5080; the P07 folder listened on 8007, this P08 folder on 8008 (HOTEL_HTTP_PORT in .env) so it can run next to
  the other practice folders. The contract's `servers` entry says the same.

## API tests
- Search: GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14 → 200 and the exact body with R7 and R8.
- Book, then book again: POST Maya R7 12–14 → 201 {"id":"R101",…}; POST Omar R7 13–15 → 409 Unavailable.
- Wrong dates: POST with checkOut equal to checkIn → 400 InvalidDates as application/problem+json.
- Cancel twice: POST Maya, DELETE /reservations/R101 → 204, again → 404 NotFound.
- Broken on purpose: with 409 changed to 201 in the second test, `dart test` showed
  "Expected: <201> Actual: <409>" and "+3 -1: Some tests failed."; changed back: "+15: All tests passed!".

## Where the new code lives
- lib/api.dart: outside the four modules, imports only rooms.dart and reservations.dart (public contracts),
  so the three border checks need nothing new.
- PostgresRoomCatalog (lib/rooms/src) and PostgresReservationStore (lib/reservations/src): internal code;
  only bin/main.dart names them.
- Unit of work: bin/main.dart creates one PostgresReservationStore per request and calls saveChanges at
  the end, so BookingService.cancel still only changes the object; the UPDATE happens after the work.

## After
- Checks: `dart test` → +15: All tests passed! (8 behaviour + 3 architecture + 4 API).
- Seven answers: all seven requests in docs/api-check.md matched exactly (✓ ×7).
- Restart check: R102 booked, app stopped and started again, the search still lists only R8; psql shows
  R101 Cancelled and R102 Confirmed.

# P08 design notes

## Measured before the cache
1,000 searches for 12–14 Nov: GET /stats difference {"searches":1000,"databaseQueries":2000,"cacheHits":0,"cacheMisses":0};
average 3.2 ms, p95 5.6 ms (first run; 1.6–1.7 ms / 2.3–2.4 ms once warm).

## Cache rule
Booking never reads the cache: POST /reservations and DELETE /reservations/{id} go through BookingService to
PostgreSQL; only GET /rooms/availability reads Redis, and only for the list it shows.

## Where the new code lives
- Stats and CountingReservationStore: lib/api.dart (outside the modules; a decorator around any store).
- AvailabilityCache, KeyValueStore, RedisKeyValueStore: lib/api_cache.dart (outside the modules).
- The wiring (bin/main.dart) connects to Redis once and wraps the PostgreSQL store in the counting store.
- Two measurement switches in the wiring: --no-cache (Step 1) and --no-invalidation (Step 5). I used
  them to measure the state before the cache and to reproduce the stale result with the final code.

## After
- Checks: `dart test` → +17: All tests passed! (8 behaviour + 3 architecture + 6 API).
- Two measurements: 2,000 database queries without the cache, 2 with it (999 hits, 1 miss); times about
  equal on this laptop with two rooms (docs/cache-experiment.md).
- Stale result and its fix: without invalidation the search after Maya's booking still listed R7 (Omar
  still got 409); with the version raise the same search listed only R8.
