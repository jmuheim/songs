## 2026-12-05 — Every song names a Gastgeber

**Context:** The Gastgeber tag was optional: `validate_song!` required a Sprache and a Genre, and nothing else, on the grounds that not every song needs a host attached. Two songs had slipped in without one (One Love, Abiglüte am Zürisee). A song with no Gastgeber still showed while every host was ticked, but in a session it vanished from everyone's list as soon as the host unticked anybody in „Lieder von" ([the host sets who is present for the whole session](2026-10-31-the-host-sets-who-is-present-for-the-whole-session.md)). So it was left out of exactly the evenings the filter is for, with nothing to say why.

**Decision:** Every song names at least one Gastgeber. `validate_song!` aborts the build without one, as it does without a Sprache or a Genre. The two songs got `Josua, Monika`. The spec fixture Riptide, which had stood for the song without a host, got `Daniel`.

**Reasoning:** Every song in the book is somebody's, because somebody brought it to an evening. A host-less song is an oversight, not a state the book has a use for. It is an easy oversight to make, because the song looks fine everywhere until a session filters it out. Required tags are caught when the song is built, not halfway through an evening.

The filter's handling of a song with no host stays as it was in `toc-filter.js` (it hides while some host is unticked): with the tag required, nothing reaches it any more. Tearing it out would mean changing the filter for no gain. A tab never says who hosts a song, so the `tab-to-song` skill asks the user rather than guessing.
