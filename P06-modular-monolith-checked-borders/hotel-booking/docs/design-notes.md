# P03 design notes

## Why design before code
Low-level design decides which classes the app has, what each one keeps and does, and which class
calls which, before anyone types code: changing a box in a diagram is cheaper than changing the code.

## Where the methods live
- Cancel() lives in Reservation, because cancelling changes the reservation's own status; nothing is deleted.
- HasOverlap(room, stay) lives in ReservationStore, because only the store can see all the reservations.

## Activity traces
- Omar, R7, 13–15 November (Maya has 12–14): Check-out after check-in? Yes. A Confirmed booking shares a
  night? Yes, the 13th. Ends at "Unavailable · save nothing".
- Nora, R7, 14–16 November (Maya has 12–14): Check-out after check-in? Yes. A Confirmed booking shares a
  night? No (Maya leaves on the 14th). Save as Confirmed, send the email, ends at "Accepted R102".
- Omar, R8, 15–15 November: Check-out after check-in? No. Ends at "InvalidDates · save nothing";
  the second diamond is never reached.

## Prediction
Nora asks for R7 on 14–16 after Maya has 12–14 and Omar was refused: Accepted R102
(Omar's refused request saved nothing, so the next id is R102). The program printed exactly that.

## The race
Prediction: R7 will have 2 Confirmed reservations for 12–14 November.
What happened: both requests ran HasOverlap() while the store was still empty, then each saved on the
strength of its own old answer, so Maya got R101 and Omar R102 for the same nights.
The problem sits between the two calls in Reserve: the check, HasOverlap(), and the act, Save().

# P04 design notes

## Refactoring
A refactoring changes how the code is organised (names, files, which class depends on what) but never
what the app does for the guest.
Must stay the same:
- the tests from Step 2: all still pass after every move;
- the demo output: the same nine lines as in P03;
- the race demo: still "Double booking!" (refactoring does not fix bugs).

## What our code breaks
- BookingService asks for exactly ReservationStore (D: dependency inversion).
  In P07 we would have to edit BookingService just to use a database.
- BookingService asks for exactly EmailSender (D and O: open/closed).
  Adding SMS confirmations would mean editing BookingService's constructor and Reserve().
- There is no way to make the email fail in a test (D), so we cannot prove a failed email keeps the booking.
- All nine classes live in one file (S: single responsibility): every change touches the same file.
- (noted) The demo pause sits inside Reserve(): left on purpose for the race; it goes when the database arrives (P09).

## Proof
- Tests: 6 passed after the refactoring, 8 after Step 7 (R6 and SMS added).
- Demo: the same nine lines as P03.
- Race: still double-booked (2 Confirmed reservations for R7).

# P06 design notes

## Before
(the P04 code, run before any move, Dart 3.13.5)
- Tests: `dart test` → +8: All tests passed!
- Demo: `dart run bin/main.dart` → the nine expected lines, ending "Confirmation emails sent: 2".
- Race: `dart run bin/main.dart --race` → "Confirmed reservations for R7 on 12-14 Nov: 2", "Double booking!".

## Modules

| Module | Public contract (others may use) | Internal code (only the module, the wiring and the tests) |
|---|---|---|
| Rooms | Room, the room catalog promise (RoomCatalog) — `lib/rooms/rooms.dart` | InMemoryRoomCatalog — `lib/rooms/src/catalog.dart` |
| Reservations | BookingService, BookingResult, Reservation, DateRange, Guest, ReservationStatus, the store promise (ReservationStore) — `lib/reservations/reservations.dart` | InMemoryReservationStore — `lib/reservations/src/store.dart` |
| Payments | PaymentStatus, the payment service promise (PaymentService) — `lib/payments/payments.dart` | SimulatedPaymentService — `lib/payments/src/simulated.dart` |
| Notifications | Confirmation, the notification sender promise (NotificationSender) — `lib/notifications/notifications.dart` | EmailNotificationSender, SmsNotificationSender — `lib/notifications/src/email.dart`, `sms.dart` |

Dart has no "internal" keyword across files of one package: `<name>.dart` is the contract and `src/` is the
internal code by convention. The convention is only a signal; `test/architecture_test.dart` is what keeps it.

Notes on the moves:
- Rooms and Notifications moved first (they need no other module), then Reservations, then Payments.
- Notifications got its own `Confirmation` (the five fields of ReservationConfirmed from contexts.md), so
  `NotificationSender` no longer takes Reservations' `Reservation`: no dependency circle.
- BookingService kept its P04 constructor (room list, store, sender). `bin/main.dart` asks
  `InMemoryRoomCatalog` for the rooms and passes `catalog.all()` in, so BookingService never names the catalog.
- The 8 test bodies did not change; only the imports and the fake sender (it records
  `confirmation.reservationId`) did. The `[r7, r8]` list in the test helper is the same room list the catalog gives.
- `bin/main.dart` is the only app file that imports `src/` code (email sender, store, catalog). The tests also
  import `src/` (store, SMS sender), which the slides allow.

## Architecture rules
1. Reservations uses only the public contracts of other modules: BookingService may use the Notifications
   contract, never the email sender, so Notifications can change how it sends without touching booking.
2. Rooms does not depend on any other module: Rooms knows nothing about reservations, money or messages;
   it is the base everything else builds on.
3. Payments and Notifications do not depend on Reservations: the arrows point one way, from Reservations
   outwards, so there is never a dependency circle.

## Broken on purpose
Adding `import 'package:hotel_booking/notifications/src/email.dart';` to `lib/reservations/src/booking.dart`
made rule 1 fail ("Reservations uses only the public contracts of other modules [E]"); the message named
`lib/reservations/src/booking.dart imports package:hotel_booking/notifications/src/email.dart`.
`dart test` ended with "+10 -1: Some tests failed." — the 8 booking tests stayed green. After removing the line: +11.
Extra check: an import of payments in `lib/rooms/src/catalog.dart` failed rule 2, and an import of
reservations in `lib/notifications/src/email.dart` failed rule 3 (both named the file and the import);
both lines were removed again.

## After
- Tests: `dart test` → +11: All tests passed! (the same 8 behaviour tests + 3 architecture checks)
- Demo: the same nine lines as in "Before" (compared with `diff`: identical).
- Race: still "Confirmed reservations for R7 on 12-14 Nov: 2" and "Double booking!" (P09 fixes it).
