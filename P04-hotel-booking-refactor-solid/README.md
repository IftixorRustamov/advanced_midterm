# P04 · Clean up the hotel booking app without changing what it does

Goal: start from the P03 app and lock its behaviour with characterization tests (package:test).
Then apply SOLID: BookingService depends on two interfaces, and the code is split into files under
`lib/`. The demo and the race must print exactly what P03 printed. Last, add the fake sender, rule R6
and an SMS sender (8 green tests).

## Requirements → where it is met

| Slide requirement / deliverable | Where |
|---|---|
| Start from the P03 app (demo + `--race` still run) | P03 output saved before any change and quoted in `docs/design-notes.md` → "Proof" |
| Step 2: P03 file moved to `lib/`, `bin/main.dart` only starts the demo | `lib/hotel_booking.dart` (now a barrel), `bin/main.dart` |
| Step 2: 6 characterization tests that pass on the P03 code | `test/booking_service_test.dart`; real run on the untouched P03 classes quoted in `docs/design-notes.md` → "Refactoring moves" (`+6: All tests passed!`) |
| 5.1 `NotificationSender` interface + `EmailNotificationSender` | `lib/notifications.dart` |
| 5.2 `ReservationStore` interface + `InMemoryReservationStore` | `lib/stores.dart` |
| 5.3 `BookingService` takes the two interfaces; `BookingResult` | `lib/booking.dart` |
| 5.4 data classes in their own file | `lib/domain.dart` (DateRange, Guest, Room, ReservationStatus, Reservation) |
| 5.5 composition root | `bin/main.dart` (the only place that names InMemoryReservationStore / EmailNotificationSender) |
| 5.6 only the test helper changes | `newService()` in the test file; the `diff` is in `docs/design-notes.md` → "Refactoring moves" |
| Tests green after every move | `docs/design-notes.md` → "Refactoring moves" (table) |
| Step 6: prove nothing changed (tests, demo, race) | `docs/design-notes.md` → "Proof" (tests, demo and race output, `diff` result) |
| 7.1 FakeNotificationSender (tests only) | `test/booking_service_test.dart` |
| 7.2 rule R6, red first, then green | `docs/requirements.md` (R6), `BookingService.reserve` try/catch + `BookingResult.notificationFailed`; red → green output in `docs/design-notes.md` → "Feel the benefit" |
| 7.3 SmsNotificationSender without touching BookingService | `lib/notifications.dart`; test 8; `diff` check in `docs/design-notes.md` → "Feel the benefit" |
| requirements.md: R1–R5 + R6 | `hotel-booking/docs/requirements.md` |
| design-notes.md: P03 answers + P04 sections Refactoring, What our code breaks (with SOLID table), Target design, Refactoring moves, Proof, Feel the benefit, Reflection | `hotel-booking/docs/design-notes.md` |
| diagrams.drawio: P03 pages + **Classes - after** (2 interfaces, 5 classes, 2 uses, 4 implements) | `hotel-booking/docs/diagrams.drawio` (6 pages) |

## How to run

```sh
cd hotel-booking
dart pub get                   # downloads package:test the first time
dart test                      # 8 tests
dart run bin/main.dart         # the normal demo
dart run bin/main.dart --race  # the race (still double-books, as it should today)
dart analyze
```

## Real sample output

`dart test`
```
00:00 +8: All tests passed!
```

`dart run bin/main.dart`: identical to P03 (`diff` against the saved P03 output is empty)
```
Free rooms 12-14 Nov: R7, R8
Maya books R7 12-14 Nov: Accepted R101
Omar books R7 13-15 Nov: Unavailable
Nora books R7 14-16 Nov: Accepted R102
Omar books R8 15-15 Nov: InvalidDates
Free rooms 12-14 Nov: R8
Maya cancels R101: True
Free rooms 12-14 Nov: R7, R8
Confirmation emails sent: 2
```

`dart run bin/main.dart --race`: identical to P03
```
Maya and Omar both book R7 for 12-14 Nov at the same moment...
Maya: Accepted R101
Omar: Accepted R102
Confirmed reservations for R7 on 12-14 Nov: 2
Double booking! Both requests checked before either one saved.
```

Line-by-line comparison with the output the untouched P03 program printed:
```
demo: identical to P03 (9 lines)
race: identical to P03 (still double-books)
```

## Simulated or left out on purpose
- Email and SMS senders are simulated. They only count, with no network. The fake sender lives
  only in the test file.
- Everything is still in memory. PostgreSQL comes in P07, as another `ReservationStore`.
- The race is **not fixed**: a refactoring must not change behaviour. The `slowStep` pause stays in
  `reserve()` for P09.
- Interface names follow Dart style: `ReservationStore` / `NotificationSender` (the slides say
  `IReservationStore` / `INotificationSender`).
- Move order: in Dart, 5.4 (domain file) was done before 5.1/5.2, because those files import
  `domain.dart`. Each move was still followed by a green test run.
