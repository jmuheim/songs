## 2026-12-06 — A playlist row is one line

**Context:** On a phone held upright, the playlist's buttons leave a title little room. Since [the playlist dialog lists the songs to order them](2026-12-01-the-playlist-dialog-lists-the-songs-to-order-them.md), a title too long for its row wrapped there, onto a second line, because the dialog has height to spare when upright. Wider screens cut it off with „…". Looking at the screenshots, the user saw rows of one and two lines mixed in the list and wanted no line breaks.

**Decision:** Every row of the playlist is one line, on a phone too. A title too long for its row ends in „…".

**Reasoning:**
- **The user's call:** „keine zeilenumbrüche!". A wrapped title made its row twice as high as the rows around it.
- **The title is still there to read.** Its row is a handle to drag, not the only place the song is named, and the beginning of a title is usually enough to tell the songs apart. The table of contents cuts long titles too.
