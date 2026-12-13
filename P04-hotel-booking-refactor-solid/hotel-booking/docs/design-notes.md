# P03 design notes

## Why design before code
Low-level design decides which classes the program has (Guest, Room, DateRange, Reservation,
ReservationStore, EmailSender, BookingService), what each one keeps and which methods it has, and
which class calls which, before anyone types code. Changing a box in a diagram is cheap; changing the
same decision in code that two screens already use is expensive. Example: the "already booked?" rule
lives once, in `DateRange.overlaps()`, so the website and the reception desk can never disagree.

## Where the methods live
- `cancel()` lives in **Reservation**, because cancelling only changes the reservation's own status
  (Confirmed → Cancelled); nothing is deleted, so the history stays in the store.
- `hasOverlap()` lives in **ReservationStore**, because only the store can see all reservations; it
  asks each one `blocks(room, stay)`, which in turn uses `DateRange.overlaps()`.
- `overlaps()` lives in **DateRange** (it only needs the two pairs of dates) and `reserve()` lives in
  **BookingService** (it runs the steps in order: check dates, check overlap, save, email, answer).

## Activity traces
- **Omar, R7, 13–15 November** (Maya has 12–14): first diamond "Check-out after check-in?" → Yes.
  Second diamond "A Confirmed booking shares a night?" → Yes, the night of the 13th. The request ends
  at "Unavailable · save nothing".
- **Nora, R7, 14–16 November** (Maya has 12–14): first diamond → Yes. Second diamond → No (Maya's
  last night is the 13th; Nora's first night is the 14th). Save the reservation as Confirmed → send
  the confirmation email → end: "Accepted + reservation id" (R102).
- **Omar, R8, 15–15 November**: first diamond "Check-out after check-in?" → No (15 is not after 15).
  The request ends at "InvalidDates · save nothing"; the second diamond is never reached.

## Prediction
Before running: Nora's line will be **Accepted R102**. She checks in on the 14th, the day Maya checks
out, so no night is shared; the id is R102 because R101 is already in the store
(`'R${101 + store.count}'`, and Omar's refused request saved nothing).

Result: the program printed `Nora books R7 14-16 Nov: Accepted R102`, as predicted.

## The race
Prediction: when Maya and Omar book R7 for 12–14 November at the same moment, R7 will end up with
**2** Confirmed reservations, because Omar's check runs while Maya's request is still waiting in the
500 ms pause (`slowStep`) between the check and the save, so it has not saved yet.

Real output of `dart run bin/hotel_booking.dart --race` (same result in 5 out of 5 runs; since P04 the
command is `dart run bin/main.dart --race` and prints the same lines):
```
Maya and Omar both book R7 for 12-14 Nov at the same moment...
Maya: Accepted R101
Omar: Accepted R102
Confirmed reservations for R7 on 12-14 Nov: 2
Double booking! Both requests checked before either one saved.
```

What happened: both requests asked the store "is R7 free?" before either one had saved, so both got
`false` and both saved a Confirmed reservation, which breaks R3. The problem sits between
`store.hasOverlap(room, stay)` and `store.save(reservation)` in `reserve()`: the
`await Future.delayed(slowStep)` between them lets the other request run, and nobody checks again
before saving (check-then-act race condition).

Timestamps from a real run of the same race, with a store that prints a line each time it is asked
and each time it saves (the program itself unchanged):
```
0.000 s  Maya clicks Book
0.006 s  hasOverlap(R7) -> false   (rows in store: 0)
0.113 s  Omar clicks Book
0.113 s  hasOverlap(R7) -> false   (rows in store: 0)
0.510 s  save(R101, Maya)   (rows in store: 1)
0.614 s  save(R102, Omar)   (rows in store: 2)
0.618 s  Maya: Accepted R101 | Omar: Accepted R102
Confirmed reservations for R7 on 12-14 Nov: 2
```
This matches the slide's timeline (checks at about 0.0 s and 0.1 s, saves at about 0.5 s and 0.6 s).
Dart runs both requests on one event loop, so there are no threads here: the `await` alone is enough
to interleave them. That is why a lock inside one program is not the real fix; P09 fixes it in the
database.

Self-review: I re-read this section against what the step asks for: a prediction, the real output,
and two sentences on what happened and between which two calls in `reserve()` it goes wrong. The two
calls were already named (`store.hasOverlap(room, stay)` and `store.save(reservation)`). The unclear
bit was the prediction. It said Omar's check runs while Maya's request "is still waiting in the slow
step", but "the slow step" is only explained further down. I changed it to "still waiting in the
500 ms pause (`slowStep`) between the check and the save".

# P04 design notes

## Refactoring
A refactoring changes how the code is organised (names, files, which types a class depends on)
but not what the program does: every request still gives exactly the same answer.

Must stay the same:
- the 6 tests from Step 2: all 6 still pass after every move;
- the demo output: the same nine lines as in P03;
- the race demo: still "Double booking!" (refactoring does not fix bugs; P09 does).

Not refactorings, so done as separate steps: the R6 rule and the SMS sender (Step 7, new behaviour)
and fixing the race (P09).

## What our code breaks
- BookingService asks for exactly ReservationStore (D: dependency inversion).
  In P07 we would have to edit BookingService just to use a database.
- BookingService asks for exactly EmailSender (D and O). To add SMS confirmations we would have to
  open BookingService and change its constructor and `reserve()`, and it is not possible to hand in a
  sender that fails, so we cannot prove that a failed email keeps the booking.

All the problems from the slide, with the P03 code they point at:

| Problem in the P03 code | Principle | Why it hurts | Fixed in P04 by |
|---|---|---|---|
| `BookingService(this.rooms, this.store, ...)` takes exactly `ReservationStore` (the list) | D | PostgreSQL in P07 means editing BookingService | `ReservationStore` is now an `abstract interface class`; the list is `InMemoryReservationStore` (`lib/stores.dart`) |
| The constructor takes exactly `EmailSender` | D, O | SMS means editing BookingService | `NotificationSender` interface (`lib/notifications.dart`); `SmsNotificationSender` added without touching `lib/booking.dart` |
| No way to make the email fail in a test | D | Cannot prove a failed email keeps the booking | `FakeNotificationSender(fail: true)` in the test file plus rule R6 |
| All nine classes in one file `bin/hotel_booking.dart` | S | Hard to find code; every change touches one file | `lib/domain.dart`, `lib/stores.dart`, `lib/notifications.dart`, `lib/booking.dart`, entry point `bin/main.dart` |
| Demo pause `slowStep` inside `reserve()` | (noted) | A real service would not pause on purpose | Left in on purpose: removing it would change the race. It goes when the database arrives (P09) |

### SOLID in our app
| Letter | In plain words | Where it shows up after P04 |
|---|---|---|
| S · Single responsibility | A class has one reason to change. | `DateRange` changes only for date rules (`lib/domain.dart`); `EmailNotificationSender` only for sending (`lib/notifications.dart`); storage only in `lib/stores.dart`. |
| O · Open/closed | Add behaviour with new code, not by editing working code. | `SmsNotificationSender` is a new class. `lib/booking.dart` was byte-for-byte unchanged by the SMS step (checked with `diff`, see "Feel the benefit"). |
| L · Liskov substitution | Every implementation can replace another one. | `BookingService` runs unchanged with `EmailNotificationSender` (demo), `SmsNotificationSender` (test 8) and `FakeNotificationSender` (tests 1–7). |
| I · Interface segregation | Keep interfaces small. | `NotificationSender` has one method, `sendConfirmation`. `ReservationStore` has only the five members BookingService and the demo use. |
| D · Dependency inversion | Important classes depend on interfaces, not on concrete helpers. | `BookingService` fields are `ReservationStore store` and `NotificationSender notifications` (interfaces). Only `bin/main.dart` (the composition root) names the concrete classes. |

## Target design
The draw.io page **Classes - after** has 2 interfaces («interface» ReservationStore, «interface»
NotificationSender), 5 classes (BookingService, InMemoryReservationStore, EmailNotificationSender,
SmsNotificationSender, «tests only» FakeNotificationSender), 2 dashed "uses" arrows and 4 dashed
"implements" lines with hollow triangles. Dart has no `I` prefix convention, so the slides'
`IReservationStore` / `INotificationSender` are `ReservationStore` / `NotificationSender` here.

| P03 class | After P04 | File |
|---|---|---|
| EmailSender | EmailNotificationSender, implements NotificationSender | lib/notifications.dart |
| ReservationStore | InMemoryReservationStore, implements ReservationStore (now the interface) | lib/stores.dart |
| BookingService, BookingResult | Same methods, and the constructor takes the two interfaces. BookingResult gets `notificationFailed` (R6) | lib/booking.dart |
| Guest, Room, DateRange, Reservation, ReservationStatus | Unchanged, only moved | lib/domain.dart |
| demo (`main`, `runDemo`, `runRace`) | Composition root, picks the real store and sender | bin/main.dart |
| (new) SmsNotificationSender / FakeNotificationSender | Implement NotificationSender | lib/notifications.dart / test/booking_service_test.dart |
| | `lib/hotel_booking.dart` only re-exports the four libraries | lib/hotel_booking.dart |

## Refactoring moves (tests run after every move)
Before the first move, the 6 characterization tests ran on the untouched P03 classes (the P03 file
only moved to `lib/hotel_booking.dart`):
```
00:00 +0: test/booking_service_test.dart: Maya gets R7 when it is free
00:00 +1: test/booking_service_test.dart: Omar is refused when a night is shared
00:00 +2: test/booking_service_test.dart: Nora can arrive on the day Maya leaves
00:00 +3: test/booking_service_test.dart: check-out must be after check-in
00:00 +4: test/booking_service_test.dart: cancelling frees the room again
00:00 +5: test/booking_service_test.dart: one confirmation per accepted booking
00:00 +6: All tests passed!
```

Then one move at a time, with `dart test` after each one:

| Move | What changed | `dart test` |
|---|---|---|
| Step 2 | The P03 file moved to `lib/hotel_booking.dart`, demo moved to `bin/main.dart`, 6 tests written | `+6: All tests passed!` (on the untouched P03 classes) |
| 1 (slide 5.4) | Data classes → `lib/domain.dart`. Done first in Dart because 5.1/5.2 import `domain.dart` | `+6: All tests passed!` |
| 2 (slide 5.1) | `NotificationSender` + rename `EmailSender` → `EmailNotificationSender` | `+6: All tests passed!` |
| 3 (slide 5.2) | `ReservationStore` becomes the interface; list store → `InMemoryReservationStore` | `+6: All tests passed!` |
| 4 (slides 5.3, 5.6) | `lib/booking.dart` with the interface constructor; barrel `lib/hotel_booking.dart`; test helper renamed | `+6: All tests passed!` |
| 5 (slide 5.5) | `bin/main.dart` becomes the composition root | `+6: All tests passed!` |
| 6 | `diff` of the test file against Step 2: only the `newService()` helper lines differ, no test body | n/a |

The `diff` from move 6 (the only lines that changed in the test file):
```
16,18c16,19
< ({BookingService service, ReservationStore store, EmailSender email}) newService() {
<   final store = ReservationStore();
<   final email = EmailSender();
---
> ({BookingService service, InMemoryReservationStore store, EmailNotificationSender email})
> newService() {
>   final store = InMemoryReservationStore();
>   final email = EmailNotificationSender();
```

## Proof
Before the first move I saved what the untouched P03 program printed, and after the moves I ran
the same commands again and compared the two with `diff`.

- Tests: **6 of 6 passed** after the refactoring, the same six names as on the P03 code above:
  ```
  00:00 +5: test/booking_service_test.dart: one confirmation per accepted booking
  00:00 +6: All tests passed!
  ```
- Demo: **same**. The `diff` of the P03 demo output and the P04 demo output prints nothing. Both
  are these nine lines:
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
- Race: **still double-booked**. The `diff` of the P03 and P04 race output is empty too. Both are:
  ```
  Maya and Omar both book R7 for 12-14 Nov at the same moment...
  Maya: Accepted R101
  Omar: Accepted R102
  Confirmed reservations for R7 on 12-14 Nov: 2
  Double booking! Both requests checked before either one saved.
  ```

Result of the line-by-line comparison:
```
demo: identical to P03 (9 lines)
race: identical to P03 (still double-books)
```

## Feel the benefit (Step 7)
- 7.1: `FakeNotificationSender` in the test file. The sixth test now checks the exact ids,
  `['R101', 'R102']`. Result: `+6: All tests passed!`.
- 7.2: the R6 test was written first and was **red** twice. First it did not even compile, because
  `BookingResult` had no `notificationFailed` yet:
  ```
  test/booking_service_test.dart:81:19: Error: The getter 'notificationFailed' isn't defined for the type 'BookingResult'.
      expect(result.notificationFailed, isTrue);
                    ^^^^^^^^^^^^^^^^^^
  +0 -1: Some tests failed.
  ```
  After only the field was added (no change in `reserve()`), it compiled but failed at run time,
  because the sender's error escaped `reserve()`:
  ```
  +6 -1: test/booking_service_test.dart: a failed confirmation keeps the booking [E]
    Bad state: The mail server is down.
    test/booking_service_test.dart 24:15      FakeNotificationSender.sendConfirmation
    package:hotel_booking/booking.dart 38:19  BookingService.reserve
  +6 -1: Some tests failed.
  ```
  After the try/catch from the slide (answer Accepted with `notificationFailed = true`), it went green:
  ```
  +7: All tests passed!
  ```
- 7.3: `SmsNotificationSender` + its test: `+8: All tests passed!`, and `lib/booking.dart` was not
  edited (`diff` against the copy taken after 7.2 is empty). The final run:
  ```
  00:00 +6: test/booking_service_test.dart: a failed confirmation keeps the booking
  00:00 +7: test/booking_service_test.dart: SMS confirmations need no change to BookingService
  00:00 +8: All tests passed!
  ```
- Demo and race after Step 7: I compared them with the P03 output once more and they are still
  identical (the same nine demo lines and the same five race lines as in "Proof"). R6 only changes
  what happens when a sender throws, and the real senders never throw.

## Reflection
The hardest part for me was the order of the moves. The slides start with the interfaces (5.1, 5.2),
but in Dart `notifications.dart` and `stores.dart` need `Reservation` from `domain.dart`, so I had to
move the data classes first or nothing would compile. I kept running `dart test` after every move,
and that is what made me trust the refactor: six times `+6: All tests passed!`, and the demo and race
output matched P03 line by line.

What surprised me was R6 going red twice. I expected one red test, but the first red was a compile
error (`notificationFailed` didn't exist yet), and only the second one, `Bad state: The mail server
is down.`, was the real behaviour I wanted to fix. The thing that paid off most was having one
`newService()` helper in the tests: the renames touched only those lines and not one test body.

Next I want to check that the P07 PostgreSQL store really plugs in as just another
`ReservationStore` without touching `BookingService`, and keep in mind that the race still
double-books until P09.
