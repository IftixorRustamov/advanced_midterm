# Hotel contexts

The contexts I worked out in P05, with the words that P07–P09 added to the code.

## Words

| Word | Meaning here | Name in our code |
|---|---|---|
| Stay | Check-in to check-out, half-open: 12–14 Nov = the nights of the 12th and 13th | DateRange |
| Reservation | Guest + room + stay + status, with an id such as R101 | Reservation |
| Confirmed | The room is promised to this guest for these nights | ReservationStatus.confirmed |
| Cancelled | The promise is withdrawn; the nights are free again | ReservationStatus.cancelled |
| Guest | The person who stays: a name and an email | Guest |
| Room | A room the hotel sells, such as R7 (Standard) | Room |
| Room catalog | The list of rooms the hotel sells | RoomCatalog |
| Free room | A room with no Confirmed reservation sharing a night with the stay | findFreeRooms |
| Book | Ask for a room for a stay | BookingService.reserve |
| Booking result | Accepted, Unavailable or InvalidDates | BookingResult |
| Overlap | Two stays that share at least one night | DateRange.overlaps |
| Confirmation | The five fields Notifications needs to tell the guest | Confirmation |
| Sender | Something that tells the guest: email or SMS | NotificationSender |
| Deposit | Money taken for a reservation (from P17) | PaymentService.takeDeposit |
| Paid / Declined | Whether a deposit was taken | PaymentStatus |
| Store | Where reservations are kept: a list, or PostgreSQL | ReservationStore |
| Reservation id | R101, R102 …, from the sequence reservation_ids (P09) | nextReservationId |
| Guard row | One row per room, only for locking (P09, Steps 5–6) | room_booking_guard |

## Rooms

Job: says which rooms the hotel sells.

Rules this context owns:
- A room number appears once.

Needs from other contexts: nothing.
Tells other contexts: the list of rooms, when asked.

## Reservations

Job: decides whether a guest gets a room for some nights, and keeps every reservation.

| Word | Meaning here |
|---|---|
| Stay | Check-in to check-out, half-open: 12–14 Nov = the nights of the 12th and 13th |
| Reservation | Guest + room number + stay + status, with an id such as R101 |
| Confirmed | The room is promised to this guest for these nights |
| Cancelled | The promise is withdrawn; the nights are free again |

Rules this context owns:
- A room never has two Confirmed reservations that share a night.
- Check-out must be after check-in.

Needs from other contexts: the list of rooms (Rooms).
Tells other contexts: ReservationConfirmed (Notifications).

## Payments

Job: takes deposits and remembers whether they were paid.

Rules this context owns:
- The deposit is 30% of the stay's price.
- Only a Paid deposit can be refunded.

Needs from other contexts: the reservation id and the amount (Reservations, from P17).
Tells other contexts: Paid or Declined.

## Notifications

Job: tells guests what happened, by email or SMS.

Rules this context owns:
- A failed message is recorded as Failed and never changes the reservation.

Needs from other contexts: ReservationConfirmed (Reservations).
Tells other contexts: nothing.

## Same word, different meaning

| Word | Rooms | Reservations | Payments | Notifications |
|---|---|---|---|---|
| Status | In service / out of service | Confirmed / Cancelled | Paid / Declined | Sent / Failed |
| Room | A sellable room with a type | The room number a reservation is for | Not used | The room number in the message |
| Cancel | Take a room off sale | Withdraw a reservation | Refund a deposit | Not used |

If Notifications could set a reservation's status to Failed, a failed SMS would take Maya's
room away from her because of a message (rule R6).

## Rule owners

| Card | Rule | Owner | Why this owner |
|---|---|---|---|
| 1 | A room never has two Confirmed reservations that share a night. | Reservations | It keeps every reservation of the room, so it can check them all together. |
| 2 | Check-out must be after check-in. | Reservations | The stay is Reservations' own word. |
| 3 | A room number appears once in the catalog. | Rooms | Rooms keeps the catalog. |
| 4 | A Cancelled reservation no longer blocks the room. | Reservations | Status Confirmed/Cancelled is Reservations' data. |
| 5 | Every Confirmed booking gets one confirmation. | Notifications | It decides how and when a guest is told. |
| 6 | The deposit is 30% of the stay's price. | Payments | Money rules belong to Payments; it asks Rooms for the nightly price. |
| 7 | Only a Paid deposit can be refunded. | Payments | Paid/Declined is Payments' data. |
| 8 | A failed message is recorded as Failed and never changes the reservation. | Notifications | Sent/Failed is Notifications' data; R6 keeps Reservations untouched. |

## Between contexts

### Reservations → Notifications: ReservationConfirmed (event)

Sent when: a reservation is saved as Confirmed.

Fields:
- reservationId: R101
- guestEmail: maya@example.com
- roomNumber: R7
- checkIn: 2026-11-12
- checkOut: 2026-11-14

Reservations does not wait for an answer. A failed message never changes R101 (rule R6).

Never crosses: Reservations' list of reservations. Notifications never reads it.

### Reservations → Rooms: which rooms exist? (question)

Sent when: the app starts (the wiring asks the catalog once).
What Reservations sends: nothing but the question.
The answer and its fields: the rooms, each with number and type.
Never crosses: reservations; Rooms knows nothing about who booked what.

### Reservations → Payments: take a deposit (question, from P17)

Sent when: a booking needs a deposit (P17's saga).
What Reservations sends: reservationId and amountCents.
The answer and its fields: Paid or Declined.
Never crosses: the guest's other reservations.
