## 2026-12-05 — Brotli, precompressed at build time

**Context:** After [the first visit shipped without comments](2026-12-05-the-first-visit-ships-without-comments-and-says-it-is-loading.md), the page still went over the wire as 158 KB: Uberspace's nginx gzips on the fly at its lowest level (1), and speaks no Brotli. The same page as a Brotli file at its best level is 96 KB.

**Decision:** `./build` writes a `.br` beside `index.html`, `sw.js` and every script and stylesheet the page loads (`precompress!`), and `.htaccess` rewrites a request for an `.html`, `.css` or `.js` to its `.br` where the browser takes Brotli and the file exists, with the file's type, `Content-Encoding: br` and the same `no-cache`. The whole first visit, the fonts aside, is ~160 KB instead of ~250 KB.

**Reasoning:**
- **Precompressed, not on the fly:** the server can't do Brotli, and at build time the best level costs 2 s once rather than CPU on every request. Raising nginx's gzip level is not ours to change on Uberspace, and would still be 121 KB.
- **Tried on the server first,** in a folder of its own on lied.li, since the deploy goes live on every push. The first try answered 404: on Uberspace a relative rewrite target needs `RewriteBase`. The second, with the real `.htaccess`, confirmed what could have broken the page or its updates: nginx passes the `.br` through unchanged; the page is found by `/` (DirectoryIndex) and with `?live=`, not only by name; `sw.js` keeps a JavaScript type (a service worker refuses another) and `no-cache` (or a new build would go unnoticed); an unchanged file still gets a 304; a browser without Brotli still gets gzip.
- **No stale `.br`:** a `.br` older than its file would be served in its place. So every build deletes them all before writing them anew, and `./build --dev` leaves none.
- **The `brotli` command, not a gem:** a native gem would have to build on both platforms in `Gemfile.lock`; the command is one `brew install` here and one `apt-get` on CI.
