# P05 · Split the hotel into bounded contexts

Goal: write down who cares about the hotel app and what "good" means (S1–S6), the hotel's words, the four
business areas (Rooms, Reservations, Payments, Notifications), who owns each rule, what crosses each border,
and draw the context map. **Design only: the P04 code is not changed**, and its 8 tests still pass.

## Requirements → where it is met

| Requirement (from the P05 slides) | Where |
|---|---|
| Step 0 · Start from the P04 app, 8 green tests | `hotel-booking/lib/`, `bin/main.dart`, `test/booking_service_test.dart` (P04 code, unchanged) |
| Step 1 · Stakeholders table | `hotel-booking/docs/quality-scenarios.md` → "Stakeholders" |
| Step 1 · S1–S6, seven lines each, every Measure has a number | `docs/quality-scenarios.md` → S3, S1, S2, S4, S5, S6 |
| Step 2 · Words table: 18 words, meaning, code name or "not in code yet" | `docs/contexts.md` → "Words" |
| Step 3 · Four contexts, each with Job and its own Words | `docs/contexts.md` → "Rooms", "Reservations", "Payments", "Notifications" |
| Step 4 · Same word, different meaning (Room, Status, Cancel) + sentence about one shared status | `docs/contexts.md` → "Same word, different meaning" |
| Step 5 · Rule owners: 8 cards, one owner and a reason each; "Rules this context owns" in every section | `docs/contexts.md` → "Rule owners" and each context section |
| Step 6 · Context map: 4 boxes (Reservations green), 3 labelled arrows from Reservations, 2 solid + 1 green dotted | `docs/diagrams.drawio` → page "Context map" |
| Step 7 · Between contexts: 3 borders with fields and "Never crosses"; "Needs from / Tells other contexts" per context | `docs/contexts.md` → "Between contexts" and each context section |
| Step 8 · Code unchanged, same 8 tests pass | verified below |
| Carried over unchanged from P03/P04 | `docs/requirements.md` (R1–R6), `docs/design-notes.md` (P03 + P04 notes), `docs/diagrams.drawio` pages Use cases, Classes, Sequence - book, Sequence - cancel, Activity - book, Classes - after |
| Small code on the slides (Notifications' `Confirmation`) | Shown as a **preview** in `docs/contexts.md`; the slide labels it P06 code, so it is added in P06, not here |

## Folder

```
P05-hotel-bounded-contexts/
├── README.md
└── hotel-booking/
    ├── docs/
    │   ├── requirements.md        R1–R6, unchanged
    │   ├── design-notes.md        P03 and P04 notes, unchanged
    │   ├── quality-scenarios.md   NEW: stakeholders and S1–S6, each with a measure
    │   ├── contexts.md            NEW: words, four contexts, rule owners, borders
    │   └── diagrams.drawio        NEW page "Context map" (plus the 6 earlier pages)
    ├── bin/main.dart              P04 demo and --race
    ├── lib/                       booking.dart, domain.dart, hotel_booking.dart, notifications.dart, stores.dart
    ├── test/booking_service_test.dart   8 tests
    ├── analysis_options.yaml
    └── pubspec.yaml
```

## How to run

```sh
cd hotel-booking
dart pub get
dart analyze
dart test
dart run bin/main.dart
dart run bin/main.dart --race
```

Open `docs/diagrams.drawio` in app.diagrams.net (File → Open from → Device) and pick the "Context map" tab.

## Real output (run on Dart 3.13.5)

```
$ dart analyze
Analyzing hotel-booking...
No issues found!

$ dart test
+8: All tests passed!

$ dart run bin/main.dart
Free rooms 12-14 Nov: R7, R8
Maya books R7 12-14 Nov: Accepted R101
Omar books R7 13-15 Nov: Unavailable
Nora books R7 14-16 Nov: Accepted R102
Omar books R8 15-15 Nov: InvalidDates
Free rooms 12-14 Nov: R8
Maya cancels R101: True
Free rooms 12-14 Nov: R7, R8
Confirmation emails sent: 2

$ dart run bin/main.dart --race
Maya and Omar both book R7 for 12-14 Nov at the same moment...
Maya: Accepted R101
Omar: Accepted R102
Confirmed reservations for R7 on 12-14 Nov: 2
Double booking! Both requests checked before either one saved.
```

## Simulated or left out on purpose

- No code changes: P05 is a design practice. Price, out-of-service, deposits and Sent/Failed are "not in code yet".
- The race still double-books (S2 is broken today); P09 fixes it.
- The S1, S2, S4 and S6 measures are **targets** for later practices (P08, P09, P21, P23, P24), not
  measurements taken today. S3 and S5 are already proven by the P04 tests (R6 and SMS).
- One open point is written in `contexts.md` (Payments): who computes the 30% deposit and whether Payments
  needs to ask Rooms for the price. P17 decides it.
- The folder is self-contained: `requirements.md`, `design-notes.md` and the six earlier draw.io pages hold the
  P03/P04 work that P05 builds on.
