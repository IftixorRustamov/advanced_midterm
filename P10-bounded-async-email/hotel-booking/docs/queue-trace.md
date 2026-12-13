# The confirmation email, taken out of the request

All runs below were made in this folder on 2026-12-13 against PostgreSQL 18 on localhost:5440 and Redis 8
on localhost:6390 (`docker compose up -d`, project `asda-p10`), with the app on localhost:8010 (the
slides use 5080). Every app was started with `HOTEL_EMAIL_SECONDS=1`, so the simulated sender takes one
second per email like a slow mail server. Before every burst the reservations were emptied
(`TRUNCATE reservations`), because the burst books the same 30 December nights every time.

## What the email was costing the guest

The app started with the email sent inside the request again (`HOTEL_EMAIL_QUEUE=off`, a measurement
switch for this "before" run):

```
$ HOTEL_EMAIL_SECONDS=1 HOTEL_EMAIL_QUEUE=off dart run bin/main.dart
Listening on http://localhost:8010  (HOTEL_EMAIL_QUEUE=off: the email is sent inside the request)

$ curl -s -o /dev/null -w "... %{http_code} in %{time_total} s" ... http://localhost:8010/reservations
POST /reservations (Maya, R7, 1-2 Dec): 201 in 1.083778 s
```

The burst (`dart run tool/burst.dart`, 30 legal bookings one after another):

```
Sending 30 bookings, one after another...

Accepted: 30
Rejected: 0
Slowest booking: 1146 ms
Total: 30.6 s

GET /stats
{"searches":0,"databaseQueries":93,"cacheHits":0,"cacheMisses":0}
```

30.6 s for 30 bookings: the slowest one took 1146 ms, and each one waited about a second for an
email about a room that was already the guest's. The real work is three database queries per booking
(93 = 30 × 3, plus the 3 of the single booking before the burst, because the app was not restarted
in between), which the queued runs below show takes a few milliseconds.

## With a queue in front of the sender

Same app, same `HOTEL_EMAIL_SECONDS=1`, with the confirmation handed to
`QueuedNotificationSender` (default bound 10, one worker). Three single bookings:

```
POST /reservations (R7, 01-02 Dec): 201 in 0.051221 s
POST /reservations (R7, 02-03 Dec): 201 in 0.007539 s
POST /reservations (R7, 03-04 Dec): 201 in 0.006712 s
```

The first request pays for opening the first pooled connection (51 ms); after that a booking takes
about 7 ms. The guest gets 201 before the email is sent: `GET /stats` straight after the first
booking showed `"notificationsAccepted":1, "notificationsCompleted":0`, and 1.5 s later
`"notificationsCompleted":1`.

## Why an unbounded queue is not the answer

The app started with `HOTEL_QUEUE_CAPACITY=10000`, which is unbounded for a burst of 30:

```
Sending 30 bookings, one after another...

Accepted: 30
Rejected: 0
Slowest booking: 85 ms
Total: 0.2 s

GET /stats
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":30,"notificationsRejected":0,"notificationsCompleted":0,"notificationsQueued":29}
```

Every booking answered at once (0.2 s for all 30), and 29 confirmations were sitting in memory with
one being sent. GET /stats 31 s later:

```
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":30,"notificationsRejected":0,"notificationsCompleted":30,"notificationsQueued":0}
```

With a burst of thirty thousand, the same queue would have taken all 30,000 jobs into memory without
refusing any. At one second per email and one worker, the last guest would get their email about
8 hours 20 minutes later (30,000 s, worked out, not measured). If the process were stopped or ran out of
memory before then, all the bookings would survive and every email still in memory would be lost.

## With a bound, and counted rejections

The app started with the default bound of 10 (`HOTEL_EMAIL_SECONDS=1` only):

```
Sending 30 bookings, one after another...

Accepted: 30
Rejected: 0
Slowest booking: 106 ms
Total: 0.3 s

GET /stats
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":11,"notificationsRejected":19,"notificationsCompleted":0,"notificationsQueued":10}
```

accepted + rejected = 11 + 19 = 30, and queued = 10 is not above the bound. Accepted is 11 and not
10, because over HTTP the worker takes the first job off the queue before the queue fills, which
frees a slot (the 11/19 split the slides predict for HTTP). Every booking still answered 201, and
PostgreSQL has all 30:

```
 reservations 
--------------
           30
(1 row)
```

The second reading, about 11 s later:

```
--- GET /stats about 11 s later:
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":11,"notificationsRejected":19,"notificationsCompleted":11,"notificationsQueued":0}
```

accepted = completed = 11, and queued = 0. Nineteen guests have a reservation and no email, and the
counter says so.

If rejected goes above zero in normal running, the queue is full when no real burst is happening.
That means the sender is too slow, or there are too few workers, or the bound is too small, and
queued shows which one.

The worker count does not change the bound. The same burst with `HOTEL_WORKERS=3`:

```
Sending 30 bookings, one after another...

Accepted: 30
Rejected: 0
Slowest booking: 101 ms
Total: 0.2 s

GET /stats
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":13,"notificationsRejected":17,"notificationsCompleted":0,"notificationsQueued":10}
--- 4 s later:
{"searches":0,"databaseQueries":90,"cacheHits":0,"cacheMisses":0,"notificationsAccepted":13,"notificationsRejected":17,"notificationsCompleted":12,"notificationsQueued":0}
```

13 accepted and 17 rejected, because three workers each freed one slot during the burst. Everything
accepted was done after about 4 s (12 completed, 0 queued, 1 still in flight, so the
accepted = completed + queued sum is off by one while a send is in progress) instead of the 11 s one
worker needed.

## What stopping the app does

The app was started, the burst was run, and after 3 s SIGINT was sent to the app's process with
`kill -INT <pid>` (the same signal as Ctrl+C in terminal 1).

With the drain (the default):

```
Stopping the app with 11 confirmations accepted and 3 sent so far...

Draining the notification queue: 7 to go
Notification worker stopped.

accepted=11  completed=11  queued=0
Nobody was owed an email.
```

The process exited 7.9 s after the signal, because the drain sent the 7 queued emails first.

Without the drain (`HOTEL_DRAIN=0`, a measurement switch for this comparison):

```
Stopping the app with 11 confirmations accepted and 3 sent so far...

(no drain) Notification worker stopped.

accepted=11  completed=4  queued=7
accepted == completed + queued: True
```

The process exited 0.8 s after the signal (the worker finished the email it was sending, which is
why completed is 4 and not 3). accepted == completed + queued is still true: the 7 jobs are counted
as queued. They were lost a moment later, when the process exited and the queue went with it. No
counter changed and nothing was logged. In both runs PostgreSQL kept all 30 reservations.

## What this design still loses

The reservation is durable and the confirmation is not. In both shutdown runs PostgreSQL kept
all 30 reservations, but the emails only survived the stop that drained. Ctrl+C, or the SIGTERM a normal
deploy sends (the app handles both), drains the queue, and the run above ended with "Nobody was owed an
email". With `HOTEL_DRAIN=0` the same stop left 7 confirmations queued, and they disappeared with the
process. `kill -9`, a crashed container or a power cut would do the same to everything queued or
being sent. No counter changes, nothing is logged, and nothing says which guests are owed an email.
The bound and the counters make the loss under a burst visible (19 rejected in my burst). They do
not prevent it.

The drain also has no time limit. A queue that keeps filling while the app stops would never empty.
A real shutdown should stop taking new work first, drain for a limited time, and then log what it
dropped.

The proper fix is a transactional outbox: write the confirmation job into PostgreSQL in the same
transaction as the reservation, so the two are saved or lost together, and let the worker read it
from there. That is P17.
