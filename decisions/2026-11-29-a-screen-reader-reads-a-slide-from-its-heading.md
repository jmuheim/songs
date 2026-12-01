## 2026-11-29 — A screen reader reads a slide from its heading

**Context:** The song book will soon be used with blind guests too, most of them on an iPhone with VoiceOver, some on Android with TalkBack. reveal.js is made for a sighted presenter, and an audit found that with a screen reader on, the book could hardly be paged or read:

- Reveal marks the deck `role="application"`. Every key is then the page's, and a screen reader stops offering its own ways to read (by line, by heading, by landmark).
- On every slide change Reveal copies the new slide's whole text into a live region (`.aria-status`): a verse read out in one go, chords and next-line preview included, with nothing to stop at or go back to.
- On a phone the book is paged by swipes. With VoiceOver or TalkBack on, the swipes are the screen reader's. The chevrons were `display: none` on a touch screen and below 500px, so there was nothing left to page with.
- The chevrons' labels are English and fixed („next slide", „below slide").
- Each time the page becomes visible again (a phone unlocked), Reveal moves the focus to `<body>`, and a screen reader with it to the top of the page.

The sibling project axipedia, a reveal.js deck too, had already been made to work with screen readers. It is made for desktops, where the keyboard pages; the song book is made for phones.

**Decision:** `style/screen-reader.js`, loaded last, puts this right on the page Reveal has built, with rules in `night.css`:

- The deck's `role="application"` is removed and the live region hidden. Instead, the focus goes to each new slide's heading (`h1` or `h2`), which gets a `tabindex="-1"` for as long as it has the focus. The table of contents, the one slide without a heading, gets a visually hidden „Inhaltsverzeichnis" at build time. Nothing takes the focus on load, and it is never taken out of a dialog or the Vollbild runway.
- The chevrons stay in the page on a touch screen, below 500px and for whoever scrolls a song live (˄ ˅ only): invisible (`opacity: 0`), out of a finger's way (`pointer-events: none`) and taking no room from the slide. The keyboard's focus shows them.
- They sit in a `<nav aria-label="Blättern">`, ˅ first, then ˄, › and ‹, and are named in German by where they lead: „Weiter: Refrain", „Nächstes Lied: Riptide".
- `focusBodyOnPageVisibilityChange` is `false`.

**Reasoning:**
- **Why the focus, not the live region:** a live region is read once, from start to end. A screen reader that has the focus on a heading says where it is and stops. From there its listener reads on line by line, repeats a line, or skips to the next heading, at their own pace, with the gestures they use everywhere else. A follower of a live-scrolled song is taken along the same way.
- **Why the heading, not the slide or its first line:** the heading is short and says which part of the song this is. A focus on the whole slide would read all of it, like the live region did.
- **Why a `tabindex` only while it has the focus:** a heading is nothing to press, and a click on one should not give it the focus. The attribute is there for the one move and gone with it.
- **Why not on load:** every other page starts a screen reader at its top, where the corner buttons are. Whoever opens the book should first hear what it is.
- **Why invisible chevrons for everyone, not a setting or a check for a screen reader:** a page cannot tell whether a screen reader is on (by design, for its users' privacy). A setting in ⚙️ would have to be found and switched on by exactly the person who cannot yet page. Invisible, the chevrons cost a sighted reader nothing.
- **Why `opacity: 0`, not `display: none` or `visibility: hidden`:** both take an element away from a screen reader too. The corner buttons already fade by their opacity.
- **Why `pointer-events: none`:** a finger's tap at the screen's edge belongs to the slide under it (a chord, a link), as before. A screen reader's activation is a click on the element itself, wherever the finger is, so it still gets through.
- **Why the edges layout below 500px too:** reveal.css falls back there to a cluster in the bottom right corner, right where ⚙️ is. Someone who explores the screen by touch would find the four chevrons and ⚙️ in one spot.
- **Why ˅ first:** it is what a listener needs after a slide's last line. Reveal's own order (left, right, up, down) puts it last.
- **Why names that say where they lead:** a sighted reader sees the next-line preview and the table of contents. „Weiter: Refrain" and „Nächstes Lied: Riptide" say the same before the step is taken, and a chevron with nowhere to go is not offered at all.
- **Why the scroller keeps ˄ ˅:** a blind guest may scroll a song for the room, and a blind host its own. ‹ › go, like the keys that would leave the song.
- **Why from outside Reveal:** `style/revealjs/` is the release's own files, so an upgrade is a copy. What Reveal does for a screen reader is undone on the page it has built. Should a new version change any of it, the screen reader spec says so.
- **What the specs can't say:** no screen reader runs in them. `spec/browser/screen_reader_spec.rb` pins the roles, the names, the order, where the focus is, and that an activated chevron pages once. How it sounds is tried with VoiceOver and TalkBack on a phone. Should the invisible chevrons prove hard to find or to activate there, the fallback is an option in ⚙️ that shows them on a touch screen too.
- **Why nothing for Android yet:** on Android, Reveal binds the chevrons to `touchend` alone (against double paging in the old stock browser, and so that a tap may start a video), and a screen reader's double tap may send a click only. A workaround was written and dropped again: nobody had tried TalkBack on the book, and a fix for a failure nobody has seen is guesswork. Should TalkBack not page in a test on a device, it is looked at then.
- **Left for later:** how a line of lyrics and its chords are read (a blind guitarist needs the chords, a singer may not), a `lang` per song, and the dialogs' smaller findings.
