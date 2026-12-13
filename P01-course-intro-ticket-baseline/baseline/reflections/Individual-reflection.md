# Individual reflection — Iftixor Rustamov

**What I did:** I worked alone, so I wrote the whole baseline and checked each part myself afterwards
(Team.md). I also wrote the small Dart prototype that replays the last-ticket story.

**What was hard:** keeping "Confirmed" to one meaning. I kept wanting to write it as "the email went
out" or "the screen said OK". Writing the saved-data column for every need forced me to say what is
actually stored, and that is what makes Sold out clear: no new booking, count stays 20.

**What surprised me:** how easy overselling is. The broken stale-check model in my demo printed
`saved bookings: 21 for 20 tickets` just because there was one `await` between the check and the save.
The correct version only works because both happen in one Dart isolate with no `await` in between —
that won't hold for several processes sharing a database.

**What to check next:** in P11, what replaces that in a real server. Before that, for P02: where the app
keeps its working data before saving, and what happens to it when the process ends. And Claire still has
to answer P-1 to P-4.
