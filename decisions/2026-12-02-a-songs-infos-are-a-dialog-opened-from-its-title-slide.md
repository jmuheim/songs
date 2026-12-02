## 2026-12-02 — A song's infos are a dialog, opened from its title slide

**Context:** Every song's first sub-slide was „Infos über das Lied": its tags, its resource links and its Spielhinweise. Everybody paged past it on the way to the song, a screen reader's listener included, and a live scroll took the whole room there.

**Decision:**
- The section is a dialog of its own (`inject_song_infos`, `lib/build_helpers.rb`), opened by ℹ️ on the song's title slide, beside the ❤️. The song's first sub-slide is now its first sung one.
- One dialog a song, at the end of `<body>`. It behaves like the book's other dialogs: its title takes the focus, its keys stay out of Reveal, „Schliessen", Esc and a tap beside it close it, and the focus goes back to ℹ️.
- A YouTube link in it closes it before its video plays.
- The song files are unchanged: the section is still authored as before, and `print.html` still leaves it out.

**Reasoning:**
- **Why a dialog:** the infos are looked up now and then, not read on the way to every song. As a slide they cost every reader a step, and a blind reader a whole slide read out, before the first line.
- **Why at the end of `<body>`, not in the title slide:** reveal.js keeps every slide but the current one inert, and a follower's deck moves on while the dialog is open. A dialog inside a slide would be cut off with it, like the „Lieder von" dialog would have been.
- **Why ℹ️ beside the ❤️:** both are things to do with the song as a whole, and the title slide is where a song is picked. Its name, „Infos über das Lied", is what a screen reader hears.
- **Why the link closes the infos first:** the video's dialog then gives the focus back to ℹ️, not into a dialog that is no longer needed.
