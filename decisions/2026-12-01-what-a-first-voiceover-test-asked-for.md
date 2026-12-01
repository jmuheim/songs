## 2026-12-01 — What a first VoiceOver test asked for

**Context:** The song book was tried with VoiceOver on an iPhone, after the changes in [a screen reader reads a slide from its heading](2026-11-29-a-screen-reader-reads-a-slide-from-its-heading.md). Paging and the focus on each heading worked, and a faded corner button took one double tap. These did not:

- A filter changed in the table of contents said nothing: a screen reader hears none of the list changing.
- Every ❤️ said „Lied wünschen", not which song, and a press of one didn't say how many now wish it.
- After a dialog closed (⚙️, say), the focus was gone instead of back on the button that opened it.
- The toasts: „Du kannst jetzt wieder frei navigieren" and „Danke für deine Bereitschaft …" were read out twice, „Es geht gleich los! Das nächste Lied ist …" not at all.

**Decision:**
- After every change of one's own, the filter says how many songs it leaves, as a toast („12 Lieder gefunden"): for a Gastgeber ticked in its dialog, as the dialog closes.
- The ❤️ is labelled with the song: „Lied wünschen: Imagine, 2 Wünsche". A press shows a toast: „Imagine gewünscht, 1 Wunsch".
- `screen-reader.js` remembers the button pressed as a dialog opens, in the whole document, and gives it the focus as the dialog closes. Dialogs that open one another are one errand, and go back where it started; a dialog with nowhere to go back to leaves the focus on the slide's heading.
- Every announcement is a toast, seen and heard alike. The toast is the one live region (`role="status"`), always in the page, hidden by its opacity and empty meanwhile, its words set in one change. The self-scroll announcement comes half a second late. The 🔥 button's status text is no live region any more. Nor is the playlist dialog's line saying where a moved song now stands (`#playlist-status`): it shows under the list, since a toast behind the modal dialog would be heard by nobody. A lost connection gets its toasts („Verbindung verloren", „Wieder verbunden") anywhere in a session, not only while a song is live-scrolled: with the status text silent, a screen reader would hear of a drop from nothing else.

**Reasoning:**
- **Why a toast for the count:** the user asked for it to be seen as well as heard, and the toast already does both for the session's messages. One way of saying things, not two.
- **Why the count only as the Gastgeber dialog closes:** a modal dialog makes the rest of the page inert, a live region outside it included. Said while it is open, nobody would hear it.
- **Why the focus is given back by hand:** the browser gives it back by itself, to whatever had the focus before the dialog opened. Safari gives a pressed button no focus, so that was nothing, or something else: after a login it landed on „Lieder von", the last button the focus had been given to. The button just pressed is remembered instead. The first version watched the dialogs it found as it started, and missed „Lieder von", which comes after the script.
- **Why nothing for a screen reader alone:** what is worth saying is worth showing, and what is shown should be heard. An announcement hidden from the eye leaves a sighted helper next to a blind guest not knowing what was just said; one the eye sees but a screen reader doesn't leaves the guest out. So the toast is the live region itself, not a hidden copy of it (one was tried, and dropped at the user's word), and the 🔥 button's status text, which a screen reader heard change and nobody saw, is now only its name: the moments that matter have toasts.
- **Why opacity and always there:** the toast was filled while `visibility: hidden` and shown after, two changes, and VoiceOver read both. A region that is always in the page and changes once is the usual cure. Empty while hidden, so a screen reader finds nothing stale where it was.
- **Why the self-scroll announcement half a second late, and only that one:** „Es geht gleich los" comes with the room being taken to the next song, and the focus moving to its heading. What was being said before that was cut off; said after it, it should be heard. This is our reading of the test, not a certainty: the next test with VoiceOver says whether it holds. Every toast held back the same way was tried and dropped: a second toast within the delay replaced the first before anyone saw it.
- **Left open:** after a filter's value changes, VoiceOver's cursor goes on to another filter, seemingly at random. Our code moves no focus there. Giving the control the focus back after the change was tried on an iPhone and didn't help, so it was dropped.
- **Left for step 2:** VoiceOver stops at every chord (each one a button) and says „am" or „grosses E". How a line and its chords are read is the next thing to settle.
