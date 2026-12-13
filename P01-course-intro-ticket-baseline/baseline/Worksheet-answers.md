# Worksheet and slide-question answers (P01)

Short answers to every discussion question and game on the slides. Opinion answers are my own
(Iftixor Rustamov, working alone).

## Opening and course map

| Slide | Question | Answer |
|---|---|---|
| welcome | Which result would worry you most? | "The screen shows an error, but my booking exists." That one worries me most, because I wouldn't know what to do: book again and maybe hold two tickets, or give up a ticket I actually have. I need to know whether a booking exists and what my next step is. |
| your-lecturer | An app you use often — what must it get right? | A ticket app. It has to tell me honestly whether I actually have a ticket — a nice screen doesn't help if that part is wrong. |
| subject | 21 bookings for 20 tickets — what went wrong? | The capacity rule was broken in saved data; the screen's appearance cannot fix it. |
| why-design | What would you check before telling Alex he has a ticket? | That a confirmed booking is **saved** for the correct customer and concert (reference, status), and what evidence would expose a wrong result. |
| today | All 20 booked; Alex clicks Book? | Show "Sold out". Save no new booking; count stays 20. |
| architecture | Which part decides whether Alex gets the last ticket? | **Booking**. Email only reports the result. Game: Booking → "checks and reserves tickets"; Email → "sends messages"; correct email-failure message → "Your ticket is booked. We have not sent the email yet." (not the button colour, not "cancelled"). |
| course-map | Which opening problem do you want to solve? | The last ticket. In my prototype it only works because the check and the save run with no `await` in between; I want to see how a real server coordinates two overlapping requests (P11). |
| course-foundations | Pick one L01–P03 topic | P02 — OS, kernels and process lifecycle: observe how the booking program runs as a process; today I only state that working data and saved records are different. |
| course-shared-data | Pick one P04–L04 topic | P05/L03 — model Booking, Storage, Notification responsibilities as classes. |
| course-coordination | Pick one P07–P10 topic | P09 — estimate how many booking requests arrive when sales open. Cafeteria game: 5 in, 2 out per minute → **3 more waiting orders each minute**; "neither can continue until one gives up a tool" describes a deadlock. |
| course-data | Pick one L06–P13 topic | P11 — Protect the last seat: repair a conflicting update without overselling. |
| course-messages | Pick one P14–L09 topic | L09 — a retried/duplicated email message must not create another booking. |
| course-design | Pick one P17–P20 topic | P19 — transactional outbox: record B42 and its "send email" event reliably. |
| course-events | Pick one L11–P23 topic | P21 — a "booking confirmed" event lets another part prepare the email without making a booking. |
| course-operation | Pick one P24–L14 topic | P24 — after a release, Alex must still find B42. |
| course-evaluation | Pick one P27–P30 topic | P27 — keep "bookings ≤ capacity" visible as a fitness function. "Buzzword or useful reason?": useful = "update email without updating booking — check the extra work" and "time both versions doing the same work". |

## Booking behaviour

| Slide | Question | Answer |
|---|---|---|
| project | Alex closes the app and comes back? | The same confirmed booking with its reference and concert details. |
| click | Where is the booking remembered after closing the browser? | In the saved record (database), not on his old screen. |
| last-seat | 19/20, Alex and Emma overlap — how many confirmed? | **One**. The other gets a clear Sold out; saved total ≤ 20. |
| unsafe-sequence | Alex saves #20; Emma still saves with her old check? | Total becomes **21**: an earlier check is not a reservation. Game answer: Emma should see a clear sold-out message (not use the old count). This is a **simulated** classroom model. |
| correct-result | Showing 20 but saving 21? | Saved data breaks the invariant even if the screen hides it. |
| duplicate-click | After two clicks? | **One** confirmed booking for that concert; the second request returns it. |
| missing-reply | What should Alex do next? | **Check My bookings** — a timeout proves neither success nor failure. |
| email-failure | Which step needs another attempt? | Send the email for B42 again; keep the same booking. Game: "Your booking is saved, so you have a ticket. The email is just a message about it." |
| impatient clicker | How many bookings can one finger make? | One per customer per concert; later clicks return the existing booking. |

## Writing the baseline

| Slide | Where | Answer |
|---|---|---|
| diagnostic | Diagnostic.md | filled in |
| people | Scope.md §1 | Alex/Emma, Claire, Daniel with action + result |
| policy-questions | Scope.md §3 | P-1…P-4, owner Claire, all unresolved |
| scope | Scope.md §2 | Game: choose **see availability, book one ticket, check my saved booking**; not pizza/confetti/cancel/crypto. "Write down the question and ask the organiser" — not "make up the rule while coding". |
| requirements | Requirements.md §1 | Friday already 20 → Sold out, no new booking, count 20 |
| three-needs | Requirements.md §1 | N1–N3 with visible and saved-data result |
| rules | Requirements.md §2 | Alex with B42 clicks again → **duplicate rule**; return B42 |
| quality | Requirements.md §3 | Response time with no measurement → label **proposed / to agree** with a workload |
| acceptance-check | Requirements.md §4 | Two successful replies prove the limit held? **No** — check outcomes and final saved count |
| pair-task (done alone) | Requirements.md §2 | Sold-out requirement written. Detective game keeps "Do not save another booking for that sold-out concert" and "Time how long a booking takes; first agree users and acceptable time"; rejects shade of red / "extra enthusiasm" / "instantly, forever". |
| sketch | Context.md, context-sketch.drawio | Alex sends a booking request; app returns a booking result (8 arrows) |
| jobs | Context.md | Notification must **not** decide the last ticket; Booking owns it |
| glossary | Glossary.md | "confirmed" with two meanings → agree one meaning everywhere: **saved** |
| decision | decisions/Decision-001-one-app.md | "Separate services because modern" lacks the problem, options and extra work. Game: "one app with separate code for bookings, storage and email" and "compare running email separately with the extra work". |
| setup | — | Last-ticket rule lives in Requirements.md (Booking rules) |
| tools | Tool-access.md | "Installer downloaded" ≠ "connection tested": **No** |
| roles | Team.md | I worked alone, so: "I write the sold-out rule, then check its message and saved count myself against the retell check." |
| review | Peer-feedback.md | self-review; before/after sentence recorded (the sold-out example in Worked-example.md) |
| evidence | Evidence-plan.md | Watching the broken model = **Simulated**. Find the mistake: "show Full but still save" → corrected to "show 'This concert is sold out' and do not save another booking; total stays 20". Labels: planned a test = proposed; ran a classroom demo = simulated; tested their app = observed. Valid claims: "the demo showed how too many bookings can happen", "we have only planned to watch the demo"; invalid: "guaranteed correct for every future user", "our database is broken". |
| submission-check | — | Final change I made: the sold-out example in Worked-example.md now names Friday and rule R1 (see Peer-feedback.md). |
| next | — | "Where does the app keep its working data before it saves, and what happens to it when the process ends?" — my question for P02. |
| exit | — | Last ticket → keep bookings ≤ capacity (P11); repeated clicks → one customer, one concert, one booking; missing reply → check saved status. Final mission: book one ticket and tell the other Sold out; one booking for that concert; check whether his booking was saved. |
