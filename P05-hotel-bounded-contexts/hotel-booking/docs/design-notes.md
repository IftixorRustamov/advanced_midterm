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
