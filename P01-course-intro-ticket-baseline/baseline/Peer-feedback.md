# Self-review and limits — one requirement re-checked

I worked alone, so there was no other pair to swap with. Instead I did the review on my own work: I took
the sold-out requirement and re-read every place it appears against the slide's retell check (starting
situation, customer action, visible message, saved-data result, rule that applies).

## What I reviewed

The sold-out requirement in Requirements.md §2 and the same example repeated in Worked-example.md
("A connected example (sold out)").

## Retold in my own words

| Part | My retelling | Clear in the text? |
|---|---|---|
| Starting situation | Friday is full: 20 of 20 confirmed. | Requirements.md: yes. Worked-example.md: **no** — it said "20 tickets" without saying which concert |
| Customer action | Alex clicks Book. | yes |
| Visible message | He sees "Sold out". | yes |
| Saved-data result | No new booking is saved; the count stays 20. | yes |
| Rule that applies | R1 capacity. | **no** — neither sentence named the rule |

## Before → after

The weak one was the copy in Worked-example.md, so I changed it:

| | Wording |
|---|---|
| **Before** | Given 20 confirmed bookings for 20 tickets, when Alex clicks Book, show **Sold out**, save **no** new booking and keep the count at **20**. |
| **After** | Given 20 confirmed bookings for Friday's 20 tickets, when Alex clicks Book, show **Sold out**, save **no** new booking and keep Friday's confirmed count at **20** (rule R1, capacity). |

**Why:** capacity belongs to one concert (Glossary.md), so "20 tickets" on its own is ambiguous, and a
reader should not have to guess which rule the example checks. In Requirements.md I added "Rule that
applies: R1 capacity." under my retelling for the same reason.

Re-check after the change: both versions now name the concert, the action, the message, the saved-data
result and the rule, and they say the same thing.

## Limits I am aware of

- This is a written plan; nothing here was tested against a real app (see Evidence-plan.md labels).
- A self-review is weaker than a review by someone else: I already know what I meant, so I can miss
  wording that only a new reader would trip over.
- Cancellation, waiting list and multi-ticket policies are unresolved and owned by Claire.
- The performance target is "to agree"; no measurement exists.
