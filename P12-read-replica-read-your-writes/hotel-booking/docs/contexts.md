# Hotel contexts

## Words

| Word | Meaning here | Name in our code |
|---|---|---|
| Stay | Check-in to check-out, half-open: 12–14 Nov = the nights of the 12th and 13th | DateRange (checkIn, checkOut) |
| Reservation | Guest + room + stay + status, with an id such as R101 | Reservation (id, guest, room, stay, status) |
| Confirmed | The room is promised to this guest for these nights | ReservationStatus.confirmed |
| Guest | The person the room is promised to: a name and an email, such as Maya, maya@example.com | Guest (name, email) |
| Room | A room the hotel sells, such as R7 | Room (number, type) |
| Room type | The kind of room: R7 is Standard, R8 is Deluxe | Room.type |
| Nightly price | What one night in the room costs; Deluxe costs more than Standard | not in code yet |
| Out of service | The room is not offered to guests, for example R8 during repairs next week | not in code yet |
| Cancelled | The promise is withdrawn; the nights are free again, the reservation is kept as history | ReservationStatus.cancelled |
| Book | Ask for a room for a stay; the answer is Accepted with an id, Unavailable or InvalidDates | BookingService.reserve(guest, room, stay) |
| Cancel | Withdraw a Confirmed reservation by its id, such as R101 | BookingService.cancel(reservationId) |
| Free rooms | The rooms with no Confirmed reservation sharing a night with the stay | BookingService.findFreeRooms(stay) |
| Deposit | 30% of the stay's price, taken when the guest books | PaymentService.takeDeposit(reservationId, amountCents) (since P06; nothing calls it until P17) |
| Paid | The deposit was taken | PaymentStatus.paid (since P06) |
| Declined | The deposit could not be taken | PaymentStatus.declined (since P06) |
| Confirmation message | The email or SMS that tells the guest the room is theirs | Confirmation, NotificationSender.sendConfirmation(confirmation) (since P06; before that it took the Reservation) |
| Sent | The message reached the email or SMS provider | EmailNotificationSender.sent, SmsNotificationSender.sent (counters) |
| Failed | The message could not be sent; the booking is not affected (R6) | BookingResult.notificationFailed |

## Rooms

Job: knows which rooms the hotel sells.

| Word | Meaning here |
|---|---|
| Room | A room the hotel sells: number, type, nightly price, in or out of service (R8: Deluxe) |
| Room type | Standard or Deluxe; catalog data, not a fixed list |
| Nightly price | What one night costs; depends on the room type |
| Out of service | The room is taken off sale and not offered to guests |

Rules this context owns:
- A room that is out of service is not offered to guests.
- The nightly price depends on the room type (Deluxe costs more than Standard).

Needs from other contexts: nothing.
Tells other contexts: nothing; it answers "which rooms exist?" when Reservations asks.

## Reservations

Job: decides whether a guest gets a room for some nights, and keeps every reservation.

| Word | Meaning here |
|---|---|
| Stay | Check-in to check-out, half-open: 12–14 Nov = the nights of the 12th and 13th |
| Reservation | Guest + room number + stay + status, with an id such as R101 |
| Confirmed | The room is promised to this guest for these nights |
| Cancelled | The promise is withdrawn; the nights are free again |
| Guest | The person a reservation belongs to: name and email |
| Book | Ask for a room for a stay: Accepted with an id, Unavailable or InvalidDates |
| Cancel | Withdraw a reservation; it stays in the list as Cancelled |
| Free rooms | Rooms with no Confirmed reservation sharing a night with the stay |

Rules this context owns:
- A room never has two Confirmed reservations that share a night.
- Check-out must be after check-in.
- Cancelling a reservation frees its nights for new bookings.

Needs from other contexts: the list of rooms (Rooms); from P17, a deposit taken (Payments).
Tells other contexts: ReservationConfirmed (Notifications).

## Payments

Job: takes deposits and records whether they were paid.

| Word | Meaning here |
|---|---|
| Deposit | 30% of the stay's price, taken when the guest books |
| Paid | The deposit was taken |
| Declined | The deposit could not be taken |

Rules this context owns:
- The deposit is 30% of the stay's price.
- Only a Paid deposit can be refunded.

Needs from other contexts: the nightly price (Rooms), to work out the deposit.
Tells other contexts: Paid or Declined, as the answer to "take a deposit" (from P17).

## Notifications

Job: tells guests what happened, by email or SMS.

| Word | Meaning here |
|---|---|
| Confirmation message | The email or SMS that tells the guest "Room R7 is yours for 12–14 Nov" |
| Sent | The message was handed to the provider |
| Failed | The message could not be sent; recorded as Failed |

Rules this context owns:
- A failed message is recorded as Failed and never changes the reservation.

Needs from other contexts: the five fields of ReservationConfirmed (from Reservations), nothing else.
Tells other contexts: nothing.

## Same word, different meaning

| Word | Rooms | Reservations | Payments | Notifications |
|---|---|---|---|---|
| Room | R8: Deluxe, nightly price, out of service | Just the number R8 on a reservation | Not used | Text in the message: "Room R8" |
| Status | In service / out of service | Confirmed / Cancelled | Paid / Declined | Sent / Failed |
| Cancel | Take a room off sale | Withdraw a reservation | Refund a deposit | Not used |

If Notifications could set a reservation's status to Failed, a failed SMS would overwrite
Confirmed and Maya would lose R7 because of a message, which breaks rule R6: a failed
message must never undo or hide a saved booking.

## Rule owners

| Card | Rule | Owner | Why this owner |
|---|---|---|---|
| 1 | A room never has two Confirmed reservations that share a night. | Reservations | It keeps every reservation of the room, so it can check them all together. |
| 2 | Check-out must be after check-in. | Reservations | The stay (DateRange) is Reservations' own word; no other context reads the dates to decide anything. |
| 3 | Cancelling a reservation frees its nights for new bookings. | Reservations | It owns the Confirmed/Cancelled status and the overlap check that reads it. |
| 4 | A room that is out of service is not offered to guests. | Rooms | Rooms keeps the out-of-service flag; Reservations only asks it which rooms are on sale. |
| 5 | The nightly price depends on the room type (Deluxe costs more than Standard). | Rooms | Rooms keeps the type and the price of every room. |
| 6 | The deposit is 30% of the stay's price. | Payments | Money rules belong to Payments; it asks Rooms for the nightly price. |
| 7 | Only a Paid deposit can be refunded. | Payments | Payments keeps each deposit's status, Paid or Declined. |
| 8 | A failed message is recorded as Failed and never changes the reservation. | Notifications | Notifications keeps each message and its delivery status; it never sees Reservations' data. |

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

In code (P06): the five fields are Notifications' own type `Confirmation` in
`lib/notifications/notifications.dart`.

### Reservations → Rooms: which rooms exist? (question)

Sent when: the app starts and builds BookingService, which needs the room list to search free rooms and to book.

What Reservations sends: nothing but the question.

The answer and its fields: each room's number and type, for example R7 Standard, R8 Deluxe.

Never crosses: reservations, stays and guests. Rooms never asks about reservations, so there is no arrow back.

In code (P06): `RoomCatalog.all()` in `lib/rooms/rooms.dart`; the wiring passes the list into BookingService.

### Reservations → Payments: take a deposit (question, from P17)

Sent when: a guest books, once the booking saga arrives in P17.

What Reservations sends: the reservation id (R101) and the amount (in cents).

The answer and its fields: Paid or Declined. Reservations decides what that answer means for the booking.

Never crosses: card details and payment history stay in Payments; the reservation list stays in Reservations.
A Paid deposit never decides whether R7 is free.

In code (P06): `PaymentService.takeDeposit(reservationId, amountCents)` in `lib/payments/payments.dart`.
