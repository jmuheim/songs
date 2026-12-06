## 2026-12-06 — The chords are hidden until a reader shows them

**Context:** At a test evening most of the room only sang along, and most of them never found ⚙️'s „Akkorde anzeigen" to hide the chords they had no use for. The chords took room on every line, and made the slides smaller.

**Decision:** The chords are hidden until a reader shows them. The choice is kept on the device (`localStorage` `show-chords`) and applied as the page is parsed, so the slides are fitted as they will be read. A code block is no chord and stays: the Einleitung's Grundakkorde chart had been hidden with the chords, and would have stood empty for everyone.

**Reasoning:**
- **The musicians find the switch.** They are fewer, know what they are looking for, and can be shown it in a moment. The singers are many, and don't know there is anything to look for.
- **Kept, unlike before.** „Akkorde anzeigen" used to be on with every load. Off by default and not kept, a musician would have to switch it on again after every reload.
- **The specs keep them shown** (`window.CHORDS_SHOWN`, like `CONTROLS_STAY`): the slide zoom's exact scales are measured with them, and dozens of examples click them. One example is about the default and takes it back.
