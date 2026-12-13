# P03 · Hotel booking app: from requirements to the first code

Goal: design a small hotel booking app (requirements, use case, class, sequence and activity
diagrams), write version 1 in Dart with everything in memory, and watch two guests book the same
room with `--race`.

## Requirements → where it is met

| Slide requirement / deliverable | Where |
|---|---|
| Project made with `dart create -t console` (pubspec.yaml, analysis_options.yaml, bin/hotel_booking.dart) | `hotel-booking/` |
| R1 Search free rooms | `BookingService.findFreeRooms` in `bin/hotel_booking.dart`; Check + Proof in `docs/requirements.md` |
| R2 Book, answer with an id | `BookingService.reserve` → `BookingResult('Accepted', 'R101')` |
| R3 No clash, check-out after check-in | `DateRange.isValid`, `DateRange.overlaps`, `Reservation.blocks`, `ReservationStore.hasOverlap`; 5 examples (3 × R7, 2 × R8) in `docs/requirements.md` |
| R4 Cancel, kept as Cancelled | `Reservation.cancel`, `BookingService.cancel` |
| R5 View by id | `ReservationStore.find`; Check + Proof in `docs/requirements.md` |
| Classes from the slides: DateRange, Guest, Room, ReservationStatus, Reservation, ReservationStore, EmailSender, BookingResult, BookingService | `bin/hotel_booking.dart` (pieces 7.1–7.7, same names, same output lines) |
| Demo (9 lines) and `--race` | `runDemo`, `runRace` in `bin/hotel_booking.dart` |
| requirements.md: R1–R5, Check lines, Proof lines from real output, R3 examples | `hotel-booking/docs/requirements.md` |
| design-notes.md: Why design before code, Where the methods live, Activity traces, Prediction, The race | `hotel-booking/docs/design-notes.md` |
| diagrams.drawio, 5 pages | `hotel-booking/docs/diagrams.drawio`: **Use cases** (2 actors, 4 goals, 8 lines), **Classes** (8 boxes, 7 links), **Sequence - book** and **Sequence - cancel** (4 lifelines, 6 numbered messages each), **Activity - book** (start, 2 diamonds with Yes/No, actions, end) |

## How to run

```sh
cd hotel-booking
dart pub get
dart run bin/hotel_booking.dart           # the normal demo
dart run bin/hotel_booking.dart --race    # two guests book the same room at the same moment
dart analyze
```

Open `hotel-booking/docs/diagrams.drawio` in app.diagrams.net (File → Open from → Device).

## Real sample output

`dart run bin/hotel_booking.dart`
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

`dart run bin/hotel_booking.dart --race`: the double booking really happens
```
Maya and Omar both book R7 for 12-14 Nov at the same moment...
Maya: Accepted R101
Omar: Accepted R102
Confirmed reservations for R7 on 12-14 Nov: 2
Double booking! Both requests checked before either one saved.
```

## Simulated or left out on purpose
- Everything is kept in memory. A database comes in P07.
- `EmailSender` sends nothing. It only counts confirmations, so no network or mail account is needed.
- The 500 ms `slowStep` in `reserve()` is a deliberate demo pause that opens the check-then-save gap.
  The race is **not fixed** here: the course fixes it in P09.
- No prices, payments, logins or housekeeping (not in version 1).
- The whole program is in `bin/hotel_booking.dart`, so there is no `lib/` or `test/` folder yet.
  Tests come in P04.
- Diagrams use the Dart method names (`reserve`, `hasOverlap`), so they match the code.
