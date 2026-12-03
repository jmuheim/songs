## 2026-12-03 — The redirect to lied.li is a 301

**Context:** [The song book moves to lied.li](2026-12-03-the-song-book-moves-to-lied-li.md) redirected songs.josh.ch and www.lied.li with a 302, to be turned into a 301 once the move had proven itself. It went live the same day and was checked with `curl` on all three hosts (songs.josh.ch, www.lied.li and lied.li): the redirects keep the path and the query, lied.li serves the build the deploy wrote.

**Decision:** The redirect is a 301.

**Reasoning:** The 302 was there so that a wrong redirect would not stay in a browser. That risk is spent: the redirect is checked, the move is decided and nobody uses the book at the old address yet, so there is nobody to strand and no device holding an old copy. A 301 is what says „moved for good" to browsers and to anything that follows a link. The price is the one a 301 always has: a browser that followed it keeps going to lied.li without asking songs.josh.ch again, so putting the song book back on songs.josh.ch would not reach it. Nobody plans to.
