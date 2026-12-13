# Hotel contexts

## Words

| Word | Meaning here | Name in our code |
|---|---|---|
| Stay | Check-in to check-out, half-open: 12–14 Nov = the nights of the 12th and 13th | DateRange |
| Reservation | Guest + room + stay + status, with an id such as R101 | Reservation |
| Confirmed | The room is promised to this guest for these nights | ReservationStatus.confirmed |
| Cancelled | The promise is withdrawn; the nights are free again | ReservationStatus.cancelled |
| Guest | The person who stays, with a name and an email | Guest |
| Room | A room the hotel sells, such as R7 | Room |
| Room type | Standard or Deluxe | Room.type |
| Nightly price | What one night in a room costs; depends on the type | not in code yet |
| Out of service | The room is not offered, for example during repairs | not in code yet |
| Book | Ask for a room for a stay and get a reservation id | BookingService.reserve |
| Cancel | Withdraw a reservation | BookingService.cancel |
| Free rooms | Rooms with no Confirmed reservation that shares a night with the stay | BookingService.findFreeRooms |
| Deposit | 30% of the stay's price, taken when the guest books | not in code yet (PaymentService.takeDeposit from P06) |
| Paid | The deposit was taken | not in code yet (PaymentStatus.paid from P06) |
| Declined | The deposit could not be taken | not in code yet (PaymentStatus.declined from P06) |
| Confirmation message | The email or SMS that tells the guest the booking id | NotificationSender.sendConfirmation |
| Sent | The message reached the provider | not in code yet |
| Failed | The message could not be sent; the booking is not touched (R6) | not in code yet (notificationFailed) |

## Rooms

Job: knows which rooms the hotel sells.

| Word | Meaning here |
|---|---|
| Room | A room the hotel sells, such as R7 |
| Room type | Standard or Deluxe |
| Nightly price | What one night costs |
| Out of service | Not offered to guests |

Rules this context owns:
- A room that is out of service is not offered to guests.
- The nightly price depends on the room type.

## Reservations

Job: decides whether a guest gets a room for some nights, and keeps every reservation.

| Word | Meaning here |
|---|---|
| Stay | Check-in to check-out, half-open: 12–14 Nov = the nights of the 12th and 13th |
| Reservation | Guest + room number + stay + status, with an id such as R101 |
| Confirmed | The room is promised to this guest for these nights |
| Cancelled | The promise is withdrawn; the nights are free again |
| Guest | The person who stays |
| Book | Ask for a room and get an id |
| Cancel | Withdraw a reservation |
| Free rooms | Rooms no Confirmed reservation blocks for the stay |

Rules this context owns:
- A room never has two Confirmed reservations that share a night.
- Check-out must be after check-in.
- Cancelling a reservation frees its nights for new bookings.

Needs from other contexts: the list of rooms (Rooms).
Tells other contexts: ReservationConfirmed (Notifications).

## Payments

Job: takes deposits and records whether they were paid.

| Word | Meaning here |
|---|---|
| Deposit | 30% of the stay's price |
| Paid | The deposit was taken |
| Declined | The deposit could not be taken |

Rules this context owns:
- The deposit is 30% of the stay's price.
- Only a Paid deposit can be refunded.

## Notifications

Job: tells guests what happened, by email or SMS.

| Word | Meaning here |
|---|---|
| Confirmation message | The message with the booking id |
| Sent | The message reached the provider |
| Failed | The message could not be sent |

Rules this context owns:
- A failed message is recorded as Failed and never changes the reservation.

## Same word, different meaning

| Word | Rooms | Reservations | Payments | Notifications |
|---|---|---|---|---|
| Room | R8: Deluxe, nightly price, out of service | Just the number R8 on a reservation | Not used | Text in the message: "Room R8" |
| Status | In service / out of service | Confirmed / Cancelled | Paid / Declined | Sent / Failed |
| Cancel | Take a room off sale | Withdraw a reservation | Refund a deposit | Not used |

If Notifications could set a reservation's status to Failed, a failed SMS would overwrite Confirmed and
Maya would lose R7 because of a message: that breaks R6.

## Rule owners

| Card | Rule | Owner | Why this owner |
|---|---|---|---|
| 1 | A room never has two Confirmed reservations that share a night. | Reservations | It keeps every reservation of the room, so it can check them all together. |
| 2 | Check-out must be after check-in. | Reservations | The stay belongs to the reservation request. |
| 3 | Cancelling a reservation frees its nights for new bookings. | Reservations | It keeps the status the overlap check reads. |
| 4 | A room that is out of service is not offered to guests. | Rooms | It keeps whether a room is in service. |
| 5 | The nightly price depends on the room type. | Rooms | It keeps the type and the price. |
| 6 | The deposit is 30% of the stay's price. | Payments | Money rules belong to Payments; it asks Rooms for the nightly price. |
| 7 | Only a Paid deposit can be refunded. | Payments | It keeps each deposit's status. |
| 8 | A failed message is recorded as Failed and never changes the reservation. | Notifications | It keeps each message and its delivery status. |

## Between contexts

### Reservations → Rooms: which rooms exist? (question)
Answer: each room's number and type (R7 Standard, R8 Deluxe). From P07 the rooms come from the rooms table.

### Reservations → Payments: take a deposit (question, from P17)
Sends: reservation id and amount. Answer: Paid or Declined.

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
