## 2026-12-02 — A song speaks its own language

**Context:** The whole page was `lang="de-CH"` and no song said otherwise ([the page is German, the songs share it](2026-09-30-the-page-is-german-the-songs-share-it.md)). With VoiceOver on an iPhone, a German voice read the English songs, most of the book, as German words. A blind guitarist and other blind guests use the book.

**Decision:**
- A song's language comes from its Sprache tag (`song_lang`, `lib/build_helpers.rb`): Englisch is `en`, Italienisch `it`, Spanisch `es`. The page stays `de-CH`.
- Deutsch and Mundart stay the page's `de-CH`. „Andere" names no language.
- The language goes on what is the song's own: its title (on its title slide and in the table of contents) and its lyrics, the first line in a next-line preview included. The song book's words around them stay German: the sub-slides' headings („Strophe 1", „Refrain"), „Danach:", „Ende des Lieds", the „Infos über das Lied" slide.
- Not in `print.html`, which no screen reader reads.

**Reasoning:**
- **Why from the Sprache tag:** every song has one already, required by the build, so no song file changes, and a new song gets its language with its tag.
- **Why Mundart stays de-CH:** no screen reader has a voice for Swiss German (`gsw`). A German voice reads Mundart better than an English one, which is what a screen reader might fall back to.
- **Why not the whole slide:** a slide in English would have „Refrain" and „Danach:" read by an English voice too.
- **What is left:** a song's title within a sentence of the book's own („Nächstes Lied: Riptide" on a chevron, „Lied wünschen: Imagine" on a ❤️) is in an `aria-label` or a line of German, where a language can't be set for the title alone. A playing direction in English within a German song („_(x2)_") stays German too.
