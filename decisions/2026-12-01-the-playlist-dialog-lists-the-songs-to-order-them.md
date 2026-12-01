## 2026-12-01 — The playlist dialog lists the songs, to put them in order

**Context:** Once every device had a playlist (see [every device has a playlist of its own](2026-12-01-every-device-has-a-playlist-of-its-own.md)), its dialog in ⚙️ only explained the stars and offered „Playlist leeren". The user wanted to see the playlist there and change its order. They also wanted to be told „Playlist fertig" once its last song had been played. [The host's playlist and „Nächstes Lied"](2026-11-26-the-hosts-playlist-and-the-next-song-button.md) had chosen the order the stars were set in over a sortable list. Moving a song then meant taking its star away and setting it again.

**Decision:**
- **The dialog lists the playlist,** a song to a row: its place (a ✓ once the room has played it), its name, ↑ ↓ to move it a place, and ✕ to take it off. Its name opens the song.
- **A row can also be dragged** by its ⠿, with pointer events, so by a finger as by a mouse. The list scrolls while the pointer holds near its edge.
- **„🎉 Playlist fertig"** takes the place of „Nächstes Lied" on a song's last slide once nothing is left on the list. In a session, everyone also gets it as a toast the moment the last song left is played.
- **The note on whose playlist counts in a session** shows only in a session.

**Reasoning:**
- **↑ ↓ and dragging, both.** I recommended ↑ ↓ alone: they work the same on a phone, with a keyboard and with a screen reader. The user wanted dragging as well. So ↑ ↓ are the way that works everywhere, and dragging is the quick one for a pointer. Its grip is hidden from a screen reader, which has ↑ ↓.
- **Pointer events, not HTML drag and drop.** HTML drag and drop does nothing for a finger on iOS. Pointer events with the pointer captured on the grip work the same for a mouse and a finger. `touch-action: none` on the grip keeps a finger's drag from scrolling the list instead.
- **The order is still the stars'.** A star set later goes to the end of the list, as before. The list is a second way to the same array, not a second list.
- **Rebuilt only on change, never mid-drag.** In a session the stars are counted again every few seconds. Rebuilding the list each time would have thrown the focus and a drag in progress away.
- **„Playlist fertig" on the slide, and as a toast in a session.** On the slide it costs nothing: it fills the place „Nächstes Lied" leaves. It also reaches a follower, who has no button there. The toast fires on the change from not played to played, as the host marks it or a guest hears it from the same host. A guest who joins after the end gets no toast for an evening it missed.
- **The session note only in a session.** On a phone held sideways, the list had room for two and a half rows beside it. Outside a session the note says nothing about what the stars do there.
