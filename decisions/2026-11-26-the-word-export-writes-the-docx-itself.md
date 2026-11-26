## 2026-11-26 — The Word export writes the .docx itself

**Context:** Asked for a Word file of seven songs to print and practise from, with an easy layout and the chords shaded in colour. None of the usual tools was at hand: the `docx` npm package and python-docx weren't installed, npm couldn't reach its registry from the sandbox, and LibreOffice wasn't there to convert anything. The first file came from a throwaway Python script writing the XML parts with `zipfile`; asked to keep the way it was done for next time, it became `./word`.

**Decision:** `./word` (`lib/word_export.rb`) writes the `.docx`'s nine XML parts as strings and zips them with `zip`. It reads the songs with the build's own helpers (`CHORD_REGEX`, `song_sections`, `title_and_artist`) and takes the chord colours from `style/shared.css`. The chords stay inline, one Word character style per letter.

**Reasoning:**
- **Why not a Word library:** one would be a new dependency (a Node package, or a gem, since Ruby's standard library has no zip) for a file of a few hundred lines of XML, and the sandbox may not be able to install it. `zip` comes with macOS and the CI runner.
- **Why not Pandoc's docx writer:** it turns the build's `` `Am`{.a} `` into inline code in one style, „Verbatim Char", whatever the letter. Shading per letter would need a `reference.docx` with the styles in it, a binary file to commit and keep in step with `shared.css` by hand.
- **Why not the Python script as it was:** it repeated the chord regex, with a difference (it took `[x]` for a chord) and the colours. In Ruby it uses the build's own, as the working agreements ask, and the specs cover it.
- **Why inline chords, not above the line:** they match the song book. Chords set above the words need a monospace font or a table per line to stay in place, and a song typed into Word later would break them.
- **Why a character style per letter:** whoever prints in black and white, or finds the brown too dark, changes one style in Word, not every chord.
- **Why a long song runs on to a second page:** it keeps 12pt and every stanza whole. A smaller font to fit one page is harder to read off a music stand.
