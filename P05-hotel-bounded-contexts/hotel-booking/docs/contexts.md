# Hotel contexts

The hotel's words (its ubiquitous language), the four business areas (bounded contexts), who owns each
rule, and what crosses each border. The picture is the draw.io page "Context map" in `diagrams.drawio`.

## Words

| Word | Meaning here | Name in our code |
|---|---|---|
| Stay | Check-in to check-out, half-open: 12–14 Nov = the nights of the 12th and 13th | DateRange |
| Reservation | Guest + room + stay + status, with an id such as R101 | Reservation |
| Confirmed | The room is promised to this guest for these nights | ReservationStatus.confirmed |
| Guest | The person who sleeps in the room and gets the confirmation: Maya, maya@example.com | Guest |
| Room | One room the hotel sells, with a number and a type: R7 Standard, R8 Deluxe | Room |
| Room type | The kind of room, which decides its price: Standard or Deluxe | Room.type |
| Nightly price | What one night in a room costs; Deluxe costs more than Standard | not in code yet |
| Out of service | A room taken off sale, for example R8 during repairs next week | not in code yet |
| Cancelled | The promise is withdrawn; the nights are free again, the reservation is kept as history | ReservationStatus.cancelled |
| Book | Ask for a room for a stay; the answer is Accepted with an id, Unavailable or InvalidDates | BookingService.reserve(guest, room, stay) |
| Cancel | Withdraw a reservation by its id: "Maya cancels R101" | BookingService.cancel(reservationId) |
| Free rooms | The rooms that no Confirmed reservation blocks for a stay: 12–14 Nov → R7, R8 | BookingService.findFreeRooms(stay) |
| Deposit | 30% of the stay's price, taken when the guest books | not in code yet |
| Paid | The deposit was taken successfully | not in code yet |
| Declined | The payment provider refused the deposit | not in code yet |
| Confirmation message | The email (or SMS) that tells the guest their reservation is Confirmed | NotificationSender.sendConfirmation(reservation) |
| Sent | The message reached the email or SMS provider | not in code yet |
| Failed | The message could not be delivered; the provider was down or refused it | not in code yet |

18 words. Every code name above exists in `lib/` today (Room.type is the `type` field of Room).

## Rooms

Job: knows which rooms the hotel sells.

| Word | Meaning here |
|---|---|
| Room | One room the hotel sells: number, type, nightly price, in or out of service (R8 Deluxe) |
| Room type | Standard or Deluxe; decides the nightly price |
| Nightly price | What one night in this room costs |
| Out of service | The room is taken off sale and is not offered to guests |

Rules this context owns:
- A room that is out of service is not offered to guests (card 4).
- The nightly price depends on the room type (card 5).

Needs from other contexts: nothing.
Tells other contexts: nothing on its own; it answers Reservations' question "which rooms exist?".

## Reservations

Job: decides whether a guest gets a room for some nights, and keeps every reservation.

| Word | Meaning here |
|---|---|
| Stay | Check-in to check-out, half-open: 12–14 Nov = the nights of the 12th and 13th |
| Reservation | Guest + room number + stay + status, with an id such as R101 |
| Confirmed | The room is promised to this guest for these nights |
| Cancelled | The promise is withdrawn; the nights are free again |
| Guest | Who the reservation is for: name and email |
| Book | Ask for a room for a stay; Accepted R101, Unavailable or InvalidDates |
| Cancel | Withdraw a reservation; it stays in the store as Cancelled |
| Free rooms | Rooms from Rooms' list that no Confirmed reservation blocks for the stay |

Rules this context owns:
- A room never has two Confirmed reservations that share a night (card 1).
- Check-out must be after check-in (card 2).
- Cancelling a reservation frees its nights for new bookings (card 3).

Reservations is the core domain: correct bookings are the reason the hotel wants the app.

Needs from other contexts: the list of rooms (Rooms); from P17, Paid or Declined for a deposit (Payments).
Tells other contexts: ReservationConfirmed (Notifications).

## Payments

Job: takes deposits and records whether they were paid.

| Word | Meaning here |
|---|---|
| Deposit | 30% of the stay's price, taken when the guest books; amount in cents and a status |
| Paid | The deposit was taken; it can be refunded |
| Declined | The deposit was refused; nothing was taken |

Rules this context owns:
- The deposit is 30% of the stay's price (card 6).
- Only a Paid deposit can be refunded (card 7).

Needs from other contexts: the reservation id and the amount, sent by Reservations in "take a deposit"
(from P17). The stay's price is built from Rooms' nightly price.
Tells other contexts: nothing on its own; it answers Paid or Declined to Reservations.

Open point for P17: card 6 says Payments owns the 30% and asks Rooms for the nightly price, but the map has
no Payments → Rooms arrow yet, because today no code takes a deposit. When P17 builds the booking saga it must
choose: either Reservations sends the stay's full price and Payments works out 30% (rule stays in Payments, no
new arrow), or Payments asks Rooms for the nightly price (a fourth arrow on the map). Our preference is the
first: it keeps the money rule in Payments and the map one-way.

## Notifications

Job: tells guests what happened, by email or SMS.

| Word | Meaning here |
|---|---|
| Confirmation message | The message that tells the guest their reservation is Confirmed: "Room R7, 12–14 Nov, R101" |
| Sent | The message reached the email or SMS provider |
| Failed | The message could not be delivered; it is recorded and can be resent |

Rules this context owns:
- A failed message is recorded as Failed and never changes the reservation (card 8; requirement R6).

Needs from other contexts: the five fields of ReservationConfirmed (from Reservations). Nothing else.
Tells other contexts: nothing. It never calls Reservations back.

## Same word, different meaning

| Word | Rooms | Reservations | Payments | Notifications |
|---|---|---|---|---|
| Room | R8: Deluxe, nightly price, out of service | Just the number R8 on a reservation | Not used | Text in the message: "Room R8" |
| Status | In service / out of service | Confirmed / Cancelled | Paid / Declined | Sent / Failed |
| Cancel | Take a room off sale | Withdraw a reservation | Refund a deposit | Not used |

If Notifications could set a reservation's status to Failed, a failed SMS to Maya would overwrite R101's
Confirmed status, so R7 would look free again and Maya could lose her room because of a message, which
breaks rule R6 (a failed message must not lose a booking).

## Rule owners

| Card | Rule | Owner | Why this owner |
|---|---|---|---|
| 1 | A room never has two Confirmed reservations that share a night. | Reservations | It keeps every reservation of the room, so it can check them all together. |
| 2 | Check-out must be after check-in. | Reservations | The stay (DateRange) is a Reservations word; the rule reads only the stay's two dates. |
| 3 | Cancelling a reservation frees its nights for new bookings. | Reservations | It keeps the reservation's status, and the free-room search reads only Confirmed reservations. |
| 4 | A room that is out of service is not offered to guests. | Rooms | Rooms keeps the out-of-service flag; it hands Reservations only rooms that are on sale. |
| 5 | The nightly price depends on the room type (Deluxe costs more than Standard). | Rooms | Rooms keeps each room's type and nightly price. |
| 6 | The deposit is 30% of the stay's price. | Payments | Money rules belong to Payments; it asks Rooms for the nightly price. |
| 7 | Only a Paid deposit can be refunded. | Payments | Payments keeps each deposit and its Paid/Declined status. |
| 8 | A failed message is recorded as Failed and never changes the reservation. | Notifications | Notifications keeps each message and its Sent/Failed status; it never holds the reservation itself. |

Each card has exactly one owner; every context owns at least one rule (Rooms 2, Reservations 3,
Payments 2, Notifications 1). In the P04 code only cards 1, 2 and 3 exist, all in Reservations
(Reservation.blocks, DateRange.isValid, Reservation.cancel); card 8 is half there: R6 keeps the booking, and
the Failed record comes later.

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

Sent when: Reservations searches free rooms (R1) or books a room (R2), and needs the hotel's rooms.

What Reservations sends: nothing; it asks for all rooms that are on sale.

The answer and its fields:
- a list of rooms, each with number and type: R7 Standard, R8 Deluxe
- out-of-service rooms are left out of the answer (card 4)

Never crosses: reservations. Rooms never learns who booked which room; there is no arrow back.

### Reservations → Payments: take a deposit (question, from P17)

Sent when: from P17, while a booking is being made, before it is final.

What Reservations sends:
- reservationId: R101
- amount: the amount to charge, in cents (for example 3000 for 30.00)

The answer and its fields:
- status: Paid or Declined

Reservations decides what the answer means for the booking (P17's saga).

Never crosses: card details and the payment provider's data stay in Payments; reservations and their status
stay in Reservations. A Paid deposit never decides on its own whether R7 is free.

### How P06 writes the event in code (preview, not added in P05)

The P06 slides turn ReservationConfirmed's five fields into Notifications' own type, so Notifications no
longer needs Reservations' Reservation class. P05 changes no code; this is the target:

```dart
// lib/notifications/notifications.dart  (P06)
class Confirmation {
  const Confirmation(this.reservationId, this.guestEmail, this.roomNumber, this.checkIn, this.checkOut);

  final String reservationId;
  final String guestEmail;
  final String roomNumber;
  final DateTime checkIn;
  final DateTime checkOut;
}

abstract interface class NotificationSender {
  void sendConfirmation(Confirmation confirmation);
}
```
