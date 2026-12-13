# P01 — Course introduction and our ticket-booking project

**Goal:** turn a fictional organiser's problem (Claire, customers Alex and Emma, 20 unnumbered tickets
per concert, one ticket per customer, no payment) into a readable **project baseline** that a new reader
can follow, plus one review improvement and an individual reflection. Done alone (Iftixor Rustamov), so
the review is a self-review. The workshop is **code-free**; `prototype/` is an illustrative Dart model of
the same rules.

## Folder

```
P01-course-intro-ticket-baseline/
├── README.md
├── baseline/                      ← the workshop deliverables (the "project baseline ZIP" layout)
│   ├── Worked-example.md          last-ticket, repeat-click, missing-reply stories
│   ├── Scope.md                   people & needs, first-version scope, unresolved policies
│   ├── Requirements.md            3 actions, 2 rules (+ meaning), 3 quality concerns, acceptance examples
│   ├── Glossary.md                5 business terms
│   ├── Context.md                 ASCII context sketch (8 labelled arrows) + module jobs
│   ├── context-sketch.drawio      same sketch, editable in app.diagrams.net
│   ├── Evidence-plan.md           example → requirement → evidence (proposed / simulated / observed)
│   ├── Team.md                    who wrote / checked each part, contributions
│   ├── Tool-access.md             tool status actually observed on this Mac
│   ├── Diagnostic.md              starting-point diagnostic
│   ├── Peer-feedback.md           self-review, before → after sentence
│   ├── Worksheet-answers.md       answers to every slide question and game
│   ├── decisions/Decision-001-one-app.md   decision note (one app, three modules)
│   └── reflections/Individual-reflection.md  individual reflection
└── prototype/                     ← illustrative Dart console prototype
    ├── lib/ticket_booking.dart    Concert, Booking, BookResult, BookingStore, TicketOffice
    ├── bin/ticket_prototype.dart  demo of the Alex/Emma last-ticket story
    └── test/ticket_booking_test.dart
```

## Requirements → where it is met

| Slide requirement / deliverable | Where |
|---|---|
| People and scope (Alex/Emma, Claire, Daniel; included vs excluded) | `baseline/Scope.md` §1–2 |
| Unresolved policies with Claire as owner (waiting list, cancellation, one-ticket) | `baseline/Scope.md` §3 |
| Three actions with start / action / visible / saved-data result | `baseline/Requirements.md` §1 (N1–N3) |
| Two booking rules (capacity, duplicates) + meaning of Confirmed | `baseline/Requirements.md` §2 (R1–R3) |
| Sold-out requirement | `baseline/Requirements.md` §2 |
| Three quality concerns (+ performance "to agree") | `baseline/Requirements.md` §3 (Q1–Q4) |
| Acceptance example: last-ticket story | `baseline/Requirements.md` §4 (A1–A4) |
| Context sketch, every arrow labelled | `baseline/Context.md`, `baseline/context-sketch.drawio` |
| Five business terms | `baseline/Glossary.md` |
| Worked example read first | `baseline/Worked-example.md` |
| Example → requirement → evidence plan | `baseline/Evidence-plan.md` |
| Diagnostic | `baseline/Diagnostic.md` |
| Tool-access checklist (observed, owner, next action) | `baseline/Tool-access.md` |
| Team roles: writer + checker (one person, two passes), contributions | `baseline/Team.md` |
| One review improvement (before → after), done as a self-review | `baseline/Peer-feedback.md` |
| Individual reflection | `baseline/reflections/Individual-reflection.md` |
| Decision note | `baseline/decisions/Decision-001-one-app.md` |
| Slide questions and games | `baseline/Worksheet-answers.md` |
| Code that follows the requirements (illustrative) | `prototype/` — N1 `availability`, N2 `book`/`bookRequest`, N3 `myBookings`, R1/R2 in `TicketOffice.book`, R3 `Booking.status`, saved result `BookingStore.saveTo/loadFrom` |

## How to run the prototype

```sh
cd prototype
dart pub get
dart test        # 6 tests: A1 last ticket, A2 sold out, A3 repeat click, A4 reopen, per-concert capacity, broken model
dart run         # demo; creates output/bookings.json (not kept in the folder) and reopens it
```

## Real sample output (`dart run`, 2026-12-13, macOS arm64, Dart 3.13.5)

```
P01 ticket-booking prototype (illustrative only; workshop is code-free)
Rules: 20 unnumbered tickets per concert, one ticket per customer, no payment.

[Start] Friday concert: 19 of 20 booked
[N1 availability] Alex and Emma both see: 1 ticket left
[N2 last ticket] Alex and Emma click Book; requests overlap...
  Alex -> Confirmed B42
  Emma -> Sold out (no booking saved)
  Final confirmed count: 20/20 (R1 capacity holds: true)
[R2 repeat click] Alex clicks Book again -> Already booked B42 (no new booking saved); count still 20
[Sold out] Emma tries again -> Sold out (no booking saved); count still 20
[N3 check saved result] saved to output/bookings.json, reopened in a fresh store
  Alex opens My bookings -> [B42 Confirmed for fri (Alex)]
  Emma opens My bookings -> []
  Count after reopening: 20 (reading created no booking)

[Simulated, broken on purpose] stale-check model: Alex -> Confirmed, Emma -> Confirmed, saved bookings: 21 for 20 tickets
```

`dart test` → `+6: All tests passed!`

## Simulated or left out on purpose

- **The workshop is code-free.** The prototype is illustrative only; it is *not* the course app and is
  not evidence that a future app works (Evidence-plan.md labels it *simulated*).
- **Overlap is simulated** inside one Dart isolate: two `Future`s are in flight at once, and the
  check-and-save step has no `await` in between, so it cannot interleave. A real multi-process server
  needs a database mechanism (P11). The broken `StaleCheckTicketOffice` puts an `await` between check
  and save to reproduce the slides' 21-bookings classroom model.
- Reference numbers start at B23 in the demo only so the 20th booking is **B42**, as on the slides.
- Not modelled: payment, cancellation, waiting list, numbered seats, multi-ticket, email/"Email pending",
  timeouts, keyboard accessibility, performance (no numbers are claimed).
- People and data are fictional.
