# How far behind the replica runs

Measured on my laptop (MacBook, Apple silicon), PostgreSQL 18 in Docker, one replica on the same
machine, 2026-12-13. Primary on localhost:5442, replica on localhost:5443 (this folder's ports).

## pg_stat_replication around a burst (the slide's psql script, run three times)

`docker compose exec db psql -U hotel -d hotel`, then: part 1, `INSERT INTO lag_test SELECT g,
repeat('x', 100) FROM generate_series(1, 200000) g;`, part 3 straight away and after
`pg_sleep(1)`.

| Moment | replay_lag (run 1 / 2 / 3) | bytes_behind (run 1 / 2 / 3) |
| --- | --- | --- |
| Nothing happening | 0.8 ms / (empty) / 34 ms | 0 / 0 / 0 |
| Straight after inserting 200 000 rows | 314 ms / 220 ms / 200 ms | 30 400 160 / 11 050 016 / 23 073 584 |
| One second later | 0.6 ms / 80 ms / 278 ms | 0 / 0 / 0 |

(Empty `replay_lag` in run 2 means the replica had caught up and nothing had been written for a
while.)

## Timed until the replica had the change (`dart run tool/replica_lag.dart`)

The tool reads the primary's WAL position right after COMMIT and polls the replica's
`pg_last_wal_replay_lsn()` until it has replayed that far. Each poll is itself a round trip of
roughly half a millisecond, so the small numbers are upper bounds.

```text
Single-row writes (one INSERT, autocommit), 20 of them:
  fastest 0.9 ms, median 1.6 ms, slowest 4.9 ms
Bursts of 200 000 rows in one statement:
  run 1: the replica had the last row 188.9 ms after COMMIT
  run 2: the replica had the last row 60.9 ms after COMMIT
  run 3: the replica had the last row 198.6 ms after COMMIT
```

So one booking reaches the replica within about 1–5 ms, and three large bursts took 189, 61 and
199 ms.

## Which number to trust

Right after a large write, trust **bytes_behind**: it is the distance between two positions in
the same log, measured now. `replay_lag` is the lag of the *last change the replica confirmed*,
not of the change it is still applying: straight after the burst it said 200–314 ms while 11–30 MB
were still unapplied, and one second later it still showed 80 ms and 278 ms in runs 2 and 3 even
though bytes_behind was already 0 — an old figure, not the current state.

So a read sent to the replica within about 200 ms of a large write can miss it, and a read within
a few milliseconds of a single booking can too. (Step 3 made that moment last by pausing replay:
`bytes_behind` was 9 024 while Maya's R101 waited, and her booking page answered 404 from the
replica.)

## When a machine stops (Step 5)

- Experiment 1 — `docker compose stop replica`: reads fell back to the primary
  (`GET /reservations/R101` → 200, `Hotel-Read-From: primary`; the app logged "The replica did
  not answer (… Connection refused …); reading from the primary.") and a booking carried on as if
  nothing happened (`nora-r7.json`: `201 in 0.030703 s`). Bookings never needed the replica.
- Experiment 2 — `synchronous_commit = remote_apply`, `synchronous_standby_names = '*'`
  (`sync_state = sync`): with the replica up, a booking took `201 in 0.015833 s` and the replica
  had it straight away (`GET /reservations/R104`, no cookie → 200 from the replica). With the
  replica stopped, Ali's booking got **no answer at all** (`000 in 10.002281 s`, curl
  `--max-time 10`); on the primary the COMMIT sat in `wait_event = SyncRep` and
  `count(*) WHERE guest_name = 'Ali'` was 0. After `docker compose start replica` the count was 1:
  R105 was saved, and Ali was never told. Afterwards both settings were reset; `sync_state` is
  `async` again.

Single-row commits timed with psql `\timing` (both servers on one laptop, 5 each, ms):

| Setting | Time per commit |
| --- | --- |
| Do not wait for the replica (`local`) | 0.34 – 1.04 ms |
| Wait until the replica has it on disk (`on`) | 0.39 – 1.01 ms |
| Wait until the replica has applied it (`remote_apply`) | 0.43 – 1.05 ms |

On one laptop the wait costs a fraction of a millisecond; between two cities it would add a
network round trip to every booking — and, as experiment 2 shows, a stopped replica stops the
bookings.
