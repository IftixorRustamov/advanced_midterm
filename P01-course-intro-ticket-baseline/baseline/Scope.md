# Scope — people, needs, first-version scope and unresolved policies

Fictional brief: organiser **Claire** receives concert requests through messages and cannot keep an
accurate list. She wants customers to reserve tickets online.

## 1. People and needs (person → action → result)

| Person (fictional) | Action | Result they need |
|---|---|---|
| Customer **Alex** / **Emma** | asks for a ticket for Friday's concert | an honest result: **Confirmed** (with a booking reference such as B42) or **Sold out** — never a guess |
| Organiser **Claire** | opens Friday's confirmed list | an accurate list built from the **saved** confirmed bookings, never more than the concert's capacity |
| Support worker **Daniel** | looks up booking **B42** | enough information (customer, concert, reference, status) to tell Alex whether his booking exists **without creating another booking** |

Example sentence: *"Daniel looks up B42 to tell Alex whether his booking exists without creating another one."*

## 2. First-version scope

Classroom rules: **20 unnumbered tickets per concert, one ticket per customer per concert, no payment.**

| Included (first version) | Maps to |
|---|---|
| Customers can see a concert and its **stated availability** ("1 ticket left" is information now, not a promise) | Need N1 |
| Customers can request **one** ticket and receive a clear booking result (Confirmed / Sold out / existing booking) | Need N2 |
| Customers can reopen **My bookings** and find a saved booking | Need N3 |

| Excluded for now | Status |
|---|---|
| Payment | later — not in this version |
| Cancellation | **unresolved** — needs Claire (P-2) |
| Waiting list | **unresolved** — needs Claire (P-1) |
| Numbered seats | later |
| Several tickets for one customer | **unresolved** — needs Claire (P-3) |
| Ordering pizza, confetti, crypto payment page (from the "client wants everything" game) | rejected — no customer need in this brief |

A reader should be able to say what the first version does without assuming any excluded policy.

## 3. Unresolved policies (do not invent Claire's answer)

| ID | Question | Why it matters | Decision owner | Status |
|---|---|---|---|---|
| P-1 | Waiting list: if a ticket becomes free, who (if anyone) gets first choice? | Decides whether a freed ticket goes back on sale or to a queue; changes the Sold out message | **Claire** | unresolved |
| P-2 | Cancellation: can a customer cancel, until when, and when does capacity change? | Changes the capacity count and what "Confirmed" promises | **Claire** | unresolved |
| P-3 | Is "one ticket per customer" always the policy, or only for this first version? | The duplicate rule (R2) and the repeat-click behaviour depend on it | **Claire** | unresolved |
| P-4 | Who counts as "the same customer" (email? phone? account?) | R2 cannot be checked without an identity rule | **Claire** (I bring her the question) | unresolved |

I record Claire's answer here when it is known. None of these is an implemented feature.
