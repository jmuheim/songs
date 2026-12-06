## 2026-12-06 — The playlist's rows are handles, not links

**Context:** The playlist dialog listed each song with its name as a button that opened the song (see [the playlist dialog lists the songs to order them](2026-12-01-the-playlist-dialog-lists-the-songs-to-order-them.md)). Since [a playlist runs once it is started](2026-12-05-a-playlist-runs-once-it-is-started.md), a song opened that way is played „einfach so", without „Nächstes Lied" at its end. At a test evening the user wanted the playlist started by „Playlist starten" only. And a row could be dragged by its ⭐ alone, a small target on a phone.

**Decision:** A song's name in the list is plain text. A row is dragged by any of it but its buttons (✕, and ↑ ↓ for the keyboard). A mouse drags at once. A finger drags at once on the row's ⭐, and elsewhere once it has held still on the row for 300 ms; a finger that moves before that scrolls the list.

**Reasoning:**
- **One way to play the list.** A link in the list was a second way in, and one that left the playlist not running: the room got to a song's end and found no way on.
- **The whole row is the handle.** With no link in it, nothing else on the row needs a tap, so all of it can take the drag, and a finger finds it easily.
- **A finger holds first, except on the ⭐.** The list scrolls under a finger too, and a long playlist on a phone must stay scrollable. A drag that starts at once anywhere on the row would leave no place to scroll it from. Holding still before dragging is how a phone's own lists reorder, and the ⭐ keeps its old behaviour for whoever learned it.
