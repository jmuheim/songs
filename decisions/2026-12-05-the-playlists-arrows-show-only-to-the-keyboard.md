## 2026-12-05 — The playlist's ↑ ↓ show only to the keyboard, and a row stands out under the mouse

**Context:** In the playlist dialog every row had ↑, ↓ and ✕, which left a title little room. On a phone it wrapped onto two lines. The user asked to show ↑ ↓ only on focus, and to highlight the row under the mouse across its whole width, so that it is plain which song a ✕ takes off.

**Decision:**
- **↑ ↓ are visually hidden** until the keyboard's focus is somewhere in their row (`:has(:focus-visible)`). They take no room until then, but they stay in the page, as Tab stops and for a screen reader.
- **The row under the mouse, or with the keyboard's focus, is a shade lighter from edge to edge.** The shade is mixed from the text and the background, like the book's other derived colours.

**Reasoning:**
- **Hidden like `.visually-hidden`, not `display: none`.** ↑ ↓ are how the keyboard and a screen reader move a song, as the drag by the ⭐ is how a pointer moves one (see [the playlist dialog lists the songs to order them](2026-12-01-the-playlist-dialog-lists-the-songs-to-order-them.md)). `display: none` would have taken them from both. A screen reader's double tap is a click on the element itself, so a clipped button still works for it.
- **The whole row's focus, not only the button's.** Shown only while one of them has the focus, ↑ would vanish the moment Tab moves on to ↓, and the row would jump twice. Shown for the whole row, they appear once as the focus arrives and stay until it leaves.
- **The hover is not limited to `(hover: hover)`.** Headless Chrome on the Linux runner reports no hover, so the spec could not have tested the highlight there. On a touch screen a highlight left behind by a tap does no harm: it marks the row just touched.
