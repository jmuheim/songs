## 2026-12-02 — A screen reader hears a chord by its English name, and its fingering string by string

**Context:** A blind guitarist will use the song book. Tried with VoiceOver on an iPhone, every chord was a stop of its own (a button), read out as written: „Am" as „am", „E" as „grosses E". A chord in the middle of a word („Heu[Am]te") cut the word in two, and VoiceOver stressed both halves wrongly. The fingering tooltip was read out whole as it appeared: a tab of characters („x 0 2 2 1 0"), a jumble with no way back to a string. Three ways of reading a line were tried on a test page: every chord a button, the line in one go with the chords' names in it, and the line first with its chords after it.

**Decision:**
- Every chord stays a button, named in English as it is spoken (`aria-label`, `lang="en"`): „A minor", „F sharp minor", „B flat major", „A minor over E". Built in `chord_buttons` (`spoken_chord`).
- The fingering is a dialog the focus goes into, to a ✕, then the guitar's strings and the ukulele's one at a time („low E: muted", „A: open", „D: fret 2"), then an OK. The tab is for the eye. ✕, OK and Esc go back to the chord. ✕ and OK show only to the keyboard's focus.
- Two settings in ⚙️, kept on the device: „Akkorde auch mitten im Wort" (off: a chord moves to its word's start) and „Griffbild beim Antippen" (off: the chords are part of their line, one VoiceOver stop per line, their names in it, and no fingering).

**Reasoning:**
- **Why English names:** the book writes them internationally (B, not H). Spoken in German, „B" is B flat, and every name would need translating (H, Fis, Es). English says what is written.
- **Why a button for every chord, by default:** the guitarist needs each chord where it falls, and its fingering on a double tap. The stop at every chord is the price; whoever finds it too high switches the fingering off and hears the line in one go.
- **Why the fingering string by string:** a guitarist goes through a grip a string at a time, and may go back to one. Read out whole as it appeared, there was no going back.
- **Why ✕ and OK only for the keyboard's focus:** a finger closes the tooltip by a tap beside it, as before; to the eye the two would only crowd the tab.
- **Why settings, not a choice made for everyone:** a chord at its word's start is easier to read, for the eye as for a screen reader, but says less precisely where it falls. Who prefers which is the reader's to say.
- **Why `role="text"`:** WebKit's own role, which makes VoiceOver read a run of text and inline elements as one. Elsewhere it is ignored, and the line still reads in order.
