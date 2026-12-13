# ADR-005: a booking can be retried safely

## Status
Accepted (P11), 2026-12-13

## Context
A client that does not receive a reply cannot tell whether its booking was made. Three things
look identical from the phone — no answer:

1. the request was lost on the way and never reached the app;
2. the app crashed before COMMIT, so nothing was saved;
3. the booking committed and the reply was lost on the way back.

Only the third leaves a reservation, and nothing available to the client says which happened.
Retrying blindly is right in the first two cases and wrong in the third: P09's exclusion
constraint refuses the retry with 409, because the room is already booked — by the same guest.

We reproduced the third case in this folder before changing anything (`tool/retry_http.dart`
against the P10 code, app started with `HOTEL_SLOW_STEP=1`): attempt 1 had no answer after
500 ms, attempt 2 was answered `409 Unavailable`, and the database held exactly one row,
R101 for Maya. Her phone said she had no room; the hotel held one for her. The unit test
`the same key twice makes one booking and returns the same id` failed the same way
(`Expected: <201> Actual: <409>`).

## Decision
A client may send an `Idempotency-Key` header with POST /reservations. The key identifies the
guest's intention to book: the client makes it once, when the guest taps Book, and sends it
unchanged on every attempt at that booking. Without the header the endpoint behaves exactly as
in P10.

The server claims the key and makes the booking in ONE transaction (bin/main.dart runs the whole
request in `pool.runTx` and commits only a 2xx answer):

1. `INSERT INTO idempotency_keys (key, request_hash)` inside a savepoint — the key is the
   primary key, so a repeat collides here;
2. the P10 booking, unchanged (pre-check, nextval, INSERT inside its own savepoint, so a 23P01
   does not poison the transaction);
3. `UPDATE idempotency_keys SET reservation_id = …`; COMMIT.

A refused booking (409, 400) deletes its key and rolls back, so a later attempt is free to try.

On a collision (SQLSTATE 23505 — exactly that, nothing broader) the server does not book. It
compares the stored hash, md5 of `guestName|guestEmail|room|checkIn|checkOut`:
  - the hash matches -> answer 201 with the reservation it already made;
  - the hash differs -> answer 422 IdempotencyKeyReused.

Two requests with the same key at the same moment cannot both book: on one instance the single
pooled connection makes the second wait for the first COMMIT; across instances the second INSERT
of the key waits on the primary key for the first transaction, then finds the key taken and
answers like any retry.

The repeat is answered with the reservation id stored under the key and the status of a
successful booking. It is not a byte-for-byte replay from storage: if the reservation was
cancelled in between, the repeat still says Confirmed; DELETE (and from P12 GET) is how a client
learns the current state.

Clients retry with exponential backoff from 100 ms, doubling to a 3200 ms cap, with full jitter,
and stop at the caller's deadline measured on a monotonic clock (`withBackoff` in
lib/api_retry.dart). Only a timeout, a refused connection or a 503 is retried; never a 400, 409
or 422.

## Consequences
A retry after a lost reply is answered with the booking the first attempt made, so the guest is
never told her own room is taken, and the client does not have to work out what happened.
Measured after the change: the same `tool/retry_http.dart` run got `201 R101` on attempt 2, and
two more identical curls with `k-7f3a` got the same body byte for byte; one row in the table.

It costs a table, a row per keyed booking attempt, a savepoint per claim, and a cleanup job:
bin/main.dart deletes keys older than 24 hours at start and every hour. 24 hours comfortably
exceeds how long any client keeps retrying. A key deleted too early turns a late retry back into
a new booking (or a 409 for the guest's own room again) — do not shorten it to save space.

Requests to one instance now take turns on its one pooled connection for the length of a
transaction. That is what makes same-key attempts queue cleanly, and it also means a slow booking
holds up the next request on that instance.

The guarantee covers only what happens inside one database. If a future step calls a payment
provider, no transaction spans both, and the attempt will have to be recorded before the call and
marked complete after it.

The hash is for catching client mistakes, not attackers; md5 is enough for that.

It does not replace the exclusion constraint from P09. That stops two bookings of one room for
the same nights; this makes a repeated request get the answer the first one got. Both are
needed, and neither does the other's job.

## Rejected
Checking whether a matching booking already exists before booking: the check travels over the
same network that just failed, and "a booking like this" is not well defined when a guest may
genuinely want two rooms or two stays.

Making the client ask before retrying: it has nobody to ask, which is the situation that started
this.

Writing and committing the key first, then booking: if the server dies between the two, every
later retry is answered with a reservation id that points at nothing.

Retrying immediately, or a fixed number of times: clients that failed together come back together
(a retry storm), and a count says nothing about whether anybody is still waiting.
