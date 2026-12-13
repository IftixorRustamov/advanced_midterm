# ASDA midterm: practices P01–P12 (Dart)

One folder per practice. Each folder runs on its own and has a `README.md` with a
**Requirements → where it is met** table, the run commands, and real output.
From P03 on, the same hotel-booking app grows step by step.

| Folder | Practice | Main thing to show |
|---|---|---|
| [P01](P01-course-intro-ticket-baseline/) | Course intro: ticket-booking baseline | Scope, actions, rules, quality concerns, glossary, sketch; small Dart prototype of the last-ticket story |
| [P02](P02-os-kernels-process-lifecycle/) | OS, kernels, process lifecycle | Parent/child processes in Dart, PIDs, blocked vs running, exit code, fork/exec/wait; worksheet |
| [P03](P03-hotel-booking-first-code/) | Hotel booking: first code | Requirements R1–R5, 5 UML diagrams, in-memory app, `--race` shows the double booking |
| [P04](P04-hotel-booking-refactor-solid/) | Refactor without changing behaviour | Characterization tests first, SOLID, interfaces, same output as P03 |
| [P05](P05-hotel-bounded-contexts/) | Bounded contexts | Stakeholders, quality scenarios, glossary, 4 contexts, rule owners, context map |
| [P06](P06-modular-monolith-checked-borders/) | Modular monolith | 4 modules with public APIs, an architecture test that fails when a border is crossed |
| [P07](P07-capacity-http-api-postgres/) | Capacity + HTTP API + PostgreSQL | Capacity estimate, OpenAPI, shelf API, PostgreSQL in Docker |
| [P08](P08-cache-free-room-search/) | Cache the free-room search | `GET /stats`, Redis cache-aside, real measurements, stale-cache risk reproduced |
| [P09](P09-protect-the-last-seat/) | Protect the last seat | Double booking over HTTP, four repairs compared, exclusion constraint → 409 |
| [P10](P10-bounded-async-email/) | Bounded async email | Email out of the request, bounded queue, workers, drain on shutdown, measured |
| [P11](P11-request-failure-safe-retry/) | Request failure and safe retry | Idempotency keys, a retry returns the same booking, backoff with jitter |
| [P12](P12-read-replica-read-your-writes/) | Read replica, read-your-writes | Streaming replica, measured lag, search on the replica, own booking read from the primary |

## Before you run
- Dart 3.x. For P07–P12, Docker Desktop must be running.
- Each P07–P12 folder uses its own ports (see its README and `docker-compose.yml`).
  P09 and P10 share the Redis port 6390, so don't run those two at the same time.
- Quick check of any project: `cd <folder>/hotel-booking && dart pub get && dart analyze && dart test`
  (in P01 the project is `prototype/`, in P02 it is `p02-lab/`).
