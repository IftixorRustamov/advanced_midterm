# P06 · Turn the four contexts into modules with checked borders

Goal: move the P04 code into four modules (Rooms, Reservations, Payments, Notifications), each with a public
contract (`lib/<module>/<module>.dart`) and internal code (`lib/<module>/src/`), and add architecture tests that
fail when one module reaches into another's internals. The behaviour stays exactly the same as in P04.

## Requirements → where it is met

| Requirement (from the P06 slides) | Where |
|---|---|
| Step 1 · Lock the behaviour (8 tests, demo, race) before moving | `docs/design-notes.md` → "Before" |
| Step 2 · Four module folders, each with `src/` | `lib/rooms/`, `lib/reservations/`, `lib/payments/`, `lib/notifications/`; table in `design-notes.md` → "Modules" |
| Step 3.1 · Rooms: `Room`, `RoomCatalog` contract, internal `InMemoryRoomCatalog` | `lib/rooms/rooms.dart`, `lib/rooms/src/catalog.dart` |
| Step 3.2 · Notifications: own `Confirmation` (5 fields), `NotificationSender`, internal email + SMS senders | `lib/notifications/notifications.dart`, `lib/notifications/src/email.dart`, `src/sms.dart` |
| Step 3.3 · `reserve` builds a `Confirmation` instead of passing the `Reservation` | `lib/reservations/src/booking.dart` → `BookingService.reserve` |
| Step 4.1 · Reservations: contract exports booking + domain; internal `InMemoryReservationStore` | `lib/reservations/reservations.dart`, `src/booking.dart`, `src/domain.dart`, `src/store.dart` |
| Step 4.2 · Payments: `PaymentStatus`, `PaymentService.takeDeposit`, internal `SimulatedPaymentService` (not called yet) | `lib/payments/payments.dart`, `lib/payments/src/simulated.dart` |
| Step 5 · Wiring: `bin/main.dart` is the only app file naming internal code; `catalog.all()` passed into BookingService | `bin/main.dart` |
| Step 6 · Three architecture checks that read the import lines | `test/architecture_test.dart`; rules in `design-notes.md` → "Architecture rules" |
| Step 7 · Break the border on purpose, see it fail, undo | Real red output below; `design-notes.md` → "Broken on purpose" |
| Step 8 · 11 green, same nine demo lines, race still double-books | Output below; `design-notes.md` → "After" |
| Step 8 · ADR-001 | `docs/adr-001-modular-monolith.md` |
| Step 8 · draw.io page "Modules": 5 boxes (Reservations green, internal sender purple), 4 dashed arrows + red "Forbidden" | `docs/diagrams.drawio` → page "Modules" |
| The 8 P04 tests, only imports and fake sender adapted | `test/booking_service_test.dart` |
| P05 docs carried over | `docs/contexts.md`, `docs/quality-scenarios.md`, `docs/requirements.md`, draw.io page "Context map" |

## Folder

```
P06-modular-monolith-checked-borders/
├── README.md
└── hotel-booking/
    ├── bin/main.dart                      wiring: the only app file that names internal code
    ├── docs/
    │   ├── adr-001-modular-monolith.md    NEW
    │   ├── contexts.md
    │   ├── design-notes.md                + P06: Before, Modules, Architecture rules, Broken on purpose, After
    │   ├── diagrams.drawio                NEW page "Modules" (plus the 7 earlier pages)
    │   ├── quality-scenarios.md
    │   └── requirements.md
    ├── lib/
    │   ├── notifications/  notifications.dart, src/email.dart, src/sms.dart
    │   ├── payments/       payments.dart, src/simulated.dart
    │   ├── reservations/   reservations.dart, src/booking.dart, src/domain.dart, src/store.dart
    │   └── rooms/          rooms.dart, src/catalog.dart
    ├── test/
    │   ├── architecture_test.dart         NEW: the 3 border checks
    │   └── booking_service_test.dart      the 8 tests from P04
    ├── analysis_options.yaml
    └── pubspec.yaml
```

## How to run

```sh
cd hotel-booking
dart pub get
dart analyze
dart test
dart run bin/main.dart
dart run bin/main.dart --race
```

No other package to install: the border checks use `package:test` (as in P04) and `dart:io`.

## Real output (run on Dart 3.13.5)

```
$ dart analyze
Analyzing hotel-booking...
No issues found!

$ dart test
+11: All tests passed!

$ dart run bin/main.dart
Free rooms 12-14 Nov: R7, R8
Maya books R7 12-14 Nov: Accepted R101
Omar books R7 13-15 Nov: Unavailable
Nora books R7 14-16 Nov: Accepted R102
Omar books R8 15-15 Nov: InvalidDates
Free rooms 12-14 Nov: R8
Maya cancels R101: True
Free rooms 12-14 Nov: R7, R8
Confirmation emails sent: 2

$ dart run bin/main.dart --race
Maya and Omar both book R7 for 12-14 Nov at the same moment...
Maya: Accepted R101
Omar: Accepted R102
Confirmed reservations for R7 on 12-14 Nov: 2
Double booking! Both requests checked before either one saved.
```

The demo and race output were compared with `diff` against the unchanged P04 app in the P05 folder: identical.

### Step 7: the border broken on purpose (real run, then undone)

With `import 'package:hotel_booking/notifications/src/email.dart';` added to `lib/reservations/src/booking.dart`:

```
$ dart test
+8 -1: test/architecture_test.dart: Reservations uses only the public contracts of other modules [E]
  Expected: true
    Actual: <false>
  lib/reservations/src/booking.dart imports package:hotel_booking/notifications/src/email.dart
  package:matcher                   expect
  test/architecture_test.dart 30:7  main.<fn>
+10 -1: Some tests failed.
```

Only the architecture check failed; the 8 behaviour tests stayed green. After removing the line: `+11: All tests passed!`.
I also broke rules 2 and 3 once each (Rooms importing Payments, Notifications importing Reservations): each check
went red and named the file and import, then the lines were removed.

## Simulated or left out on purpose

- Email and SMS senders are simulated (they count messages; no network). `SimulatedPaymentService` takes no real
  card: positive amount → paid, otherwise declined. Nothing calls Payments yet (the booking saga uses it in P17).
- The race still double-books on purpose; P09 fixes it in the database.
- The border check is the slides' small import-reading test. It only reads `import` lines in `lib/<module>/`;
  `bin/` and `test/` may name internal code by design.
- `BookingService` keeps the P04 constructor (a room list), so the wiring passes `catalog.all()`; it does not hold
  a `RoomCatalog` itself. That keeps the 8 test bodies unchanged, as the slides require.
- The folder is self-contained: `requirements.md`, `design-notes.md`, `contexts.md`, `quality-scenarios.md` and
  the seven earlier draw.io pages hold the P03–P05 work that P06 builds on.
