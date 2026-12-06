# My Songs

A collection of songs I perform on guitar. Written in Markdown with inline chord notation, compiled into an interactive Reveal.js slideshow and a print-friendly version.

A live version is at [lied.li](https://lied.li).

## Features

- Swipe left/right to change songs, up/down to navigate song sections; on a computer, click the chevrons at the screen edges or use the arrow keys
- Colour-coded chords (each root letter gets its own colour)
- Each song slide ends on a small „Danach: …" preview of the next slide's heading and first line (or „Ende des Lieds" on the last one), fading in a few seconds after the slide appears, so whoever scrolls can read ahead
- A colour scheme (Dunkel, Hell, Kontrast, Graustufen, Papier, Nachtblau, Ozean, Lagerfeuer, Sonnenuntergang, Militär, Terminal, Rosa, Kunterbunt) or colours of your own for the background, text, titles, links and bold, with a colour picker each; a background picture of your own (it stays in your browser, nothing is uploaded) with a veil as strong as you like, which can glide as you go down a song (parallax); a font for the titles and one for the text, each from the same 20 (among them Atkinson Hyperlegible, Lexend and OpenDyslexic for easier reading, and a few just for fun), or the pair the scheme brings (the chords follow the text; the fingerings in code blocks stay monospace); and chord visibility (hidden until you show them, since most of a room only sings; with a screen reader in mind, also whether a chord may sit in the middle of a word, and whether a chord is a button that shows its fingering, or part of its line), all in ⚙️'s menu („Einstellungen"), a screen each for „Akkorde", „Farben", „Schriften" and „Hintergrund", beside „Playlist" and „Vollbild", remembered per device
- The three corner buttons (📖 🔥 ⚙️: on screen a book, a campfire and a gear) are filled while they stand for what is on: the table of contents, a session, an open dialog. The first time they show, their labels show too, for a few seconds. They stay up, but for while a song is live-scrolled: then they fade out a few seconds after they last showed. Tap anywhere, move the mouse, tab to one or scroll the table of contents to bring them back, and tap again to put them away at once; a swipe that pages doesn't, nor does a tap on a chord. 🔥 stays while its connection is down
- Dialogs, messages and chord fingerings are flat like the corner buttons' labels: a panel in the links' colour, the words in the background's, with pills for buttons, whatever the colour scheme. The settings, the 🔥 dialog and the playlist close with ✕ in their corner; settings that are on or off are switches
- Full screen with ⚙️ › „Vollbild", and back with another press. On an iPhone, where Safari has no full-screen mode for a web page, it asks for one swipe down instead: that makes Safari hide its bars, and they stay hidden while you page through the songs. Added to the home screen (Share › „Add to Home Screen"), the song book opens without any bars at all
- **Screen readers** — with VoiceOver or TalkBack on, each slide is read from its heading, at your own pace. The swipes are the screen reader's then, so the book is paged with four buttons under „Blättern", named by where they lead („Weiter: Refrain", „Nächstes Lied: Riptide"); they are there on a touch screen too, where nobody sees them. In a live-scrolled song, a follower's screen reader goes along to each new slide's heading. An English song is read in an English voice, its title and its lyrics, the book's own words around them in German (a song's language comes from its Sprache tag). Chords are read by their English names („A minor"), and a chord's fingering, opened with a double tap, string by string. The toasts are read out too, the table of contents' filter says how many songs it leaves, and a closed dialog gives the focus back to the button that opened it
- Tag songs (language, genre, …) and filter the table of contents by tag; a song's tags, links and alternate fingerings open with ℹ️ on its title slide
- A song's YouTube video plays right in the song book, in a dialog of its own; its other links (tab sources, …) open in a new tab, so the song book stays open and never has to load again
- **Live sync** — open the song book on your phone and follow along as the host, or a volunteer, scrolls through the evening's songs (see below)
- **A playlist, and song wishes** — tap the ⭐ on a song (in the table of contents or on its title slide) to put it on your playlist, kept on your device; once you start it, „Nächstes Lied" on a song's last slide goes on to the next one, and on to what you chose for after it, to play the book through alone or for an evening. In a session the host's playlist is everyone's, and the stars become ❤️: tap one to wish for the song, everyone sees how many want each song, and the wishes are gone with the evening
- **Offline** — once a device has opened the song book, it opens again without the network, and at once on a slow one: a service worker keeps it. A new version shows from the second visit after it went live, or at once: as soon as the device has fetched it, a dialog offers „Neu laden"
- **A small first visit** — the page carries its own code without the comments, which stay in the source, and loads only reveal.js, the session's socket client and the QR code generator as files of their own, the last two without holding anything up, and all of it compressed with Brotli at build time (the page some 96 KB over the wire). Until the slides are ready, „Liederbuch lädt …" says they are coming
- Its controls wear line icons of their own, in the text's colour whatever the scheme, not emoji, which every device draws differently ([Tabler Icons](https://tabler.io/icons), MIT). This README names them by the emoji they stand for
- Print-friendly version: open `print.html?print-pdf` in Chrome and print

## Installation

- [Ruby](https://www.ruby-lang.org/) 3.x
- [Pandoc](https://pandoc.org/): `brew install pandoc`
- [Brotli](https://github.com/google/brotli): `brew install brotli`
- [fswatch](https://github.com/emcrisostomo/fswatch) (dev watch only): `brew install fswatch`
- [browser-sync](https://browsersync.io/) (dev watch only): `npm install -g browser-sync`
- [Node.js](https://nodejs.org/) 18+ (tests only)

## Build

```bash
./build           # Build index.html, sw.js (the service worker), each with a .br for Brotli, and print.html
./build --deploy  # HTML + deploy to lied.li (manual fallback)
./build --dev     # Without the service worker and the .br files
./dev             # Watch, rebuild, and live-reload on every change (local only; builds with --dev)
```

The usual way to publish is **not** `--deploy`: a push to `master` deploys to lied.li from CI once the tests pass (`.github/workflows/test.yml`).

> Song files contain non-ASCII characters; `build` sets `LANG` and the UTF-8 encoding itself, so no `LANG=…` prefix is needed.

## Word file to print and hand out

```bash
./word Playlist.docx lueget_vo_baerg_und_tal stets_in_truure guggisbergerlied
```

Writes the songs named (by their file name in `content/songs/`, in the order given) into a Word file to print and hand out — an evening's first songs on paper, say, before anyone needs the app: two columns, the songs running on, the chords inline as grey pills with their names in white (a black-and-white printer prints them as they are), without the „Infos über das Lied" and „Spielhinweise" sections. The names share one character style in Word, „Akkord". Needs `zip`, which macOS ships with. `.docx` files in the repo root are gitignored.

To print a playlist: ⚙️ › „Playlist" › „Kopieren" puts it in the clipboard, a song to a line; paste it into Claude Code and ask for a Word file (the `songs-word-export` skill finds each song's file).

> **Dev note:** `./dev` runs browser-sync with `--no-ghost-mode`. Ghost mode (enabled by default) syncs clicks across all open tabs, which interferes with the multiplex feature — every button press would appear to fire on all "clients" simultaneously during local testing.

## Tests

```bash
npm install --prefix multiplex-server   # once
bundle exec rspec
```

**Inside Claude Code's sandbox** headless Chrome can't start (it needs the user's temp folder under `/var/folders/`, which the sandbox blocks), so a browser spec hangs there. Run the suite in two calls: `bundle exec rspec spec/unit spec/integration` in the sandbox, and `bundle exec rspec spec/browser` outside it, via an entry in `.claude/settings.local.json`:

```json
"sandbox": {
  "excludedCommands": ["bundle exec rspec spec/browser", "bundle exec rspec spec/browser/*"]
}
```

The exclusion only applies when the command *starts* with that text and contains nothing else: no `cd … &&`, no `| tail`, no `> log`, no variable in front.

The browser specs run their own multiplex server on `127.0.0.1`, on a port the OS picks (so two test runs at once don't collide), so a spec that logs in as host never broadcasts through the relay lied.li uses.

GitHub Actions runs the whole suite on every push to `master` and on every pull request (`.github/workflows/test.yml`). A green run on `master` then deploys to lied.li.

## Adding songs

Add a Markdown file to `content/songs/`, named after its own H1: lowercase the `Title - Artist` heading, drop any `.`/`,`/`'`, transliterate umlauts (`ä`→`ae`, `ö`→`oe`, `ü`→`ue`, `ß`→`ss`), and turn spaces into underscores, e.g. `# Kiss the Earth - Ajeet` → `kiss_the_earth_-_ajeet.md`, `# Über den Wolken - Reinhard Mey` → `ueber_den_wolken_-_reinhard_mey.md`. Drop the artist (just `Title`, no file suffix) for a traditional/folk song with nobody specific to credit. Chords go inline as `[Am]`, `[G7]`, etc.

Every song needs an `## Infos über das Lied` section at the top with its Sprache (language), Genre and Gastgeber (host) tags plus its resource links, one per list item:

```markdown
# Kiss the Earth - Ajeet

## Infos über das Lied

- Sprache: Englisch
- Genre: Mantra
- Gastgeber: Josua, Monika
- [Lied auf YouTube](https://youtube.com/...)

## Strophe 1

...
```

The tags and links show in the song's „Infos über das Lied", a dialog opened by ℹ️ on its title slide (together with, if present, a Spielhinweise section — see `CLAUDE.md`) and drive the Sprache/Genre filter dropdowns on the table of contents — pick a language and/or a genre to narrow the list (the two combine), „Zurücksetzen" to clear both. „Zurücksetzen" shows how many songs the list holds, „Zurücksetzen (12)", and can be pressed only while a filter is set. The Gastgeber names whoever hosts the evening the song is meant for (`Josua`, or `Josua, Monika` for more than one), for the table of contents' „Lieder von". At least one Sprache, one Genre and one Gastgeber tag are **required**: the build aborts on a song missing any of them. Tags are free text, so pick a vocabulary and keep it consistent (e.g. `Deutsch`, `Englisch`, `Mundart` for the Sprache; `Pop`, `Rock`, `Schlager`, `Country`, `Traditionell`, `Mantra`, `Kids` for the Genre). A song in more than one genre names them on its one Genre line, comma-separated: `- Genre: Traditionell, Kids`.

Nothing but blank lines may sit between the H1 and the first H2 — a capo note or any other aside goes into the `## Infos über das Lied` list instead (e.g. `- Capo: 3. Bund`); the build aborts otherwise.

## Live sync (multiplex)

The song book uses the [Reveal.js multiplex plugin](https://revealjs.com/multiplex/) so everyone in the room can follow along on their own device — from song to song, led by the evening's host or by a volunteer.

Each evening is a **session** („Singrunde" on screen) of its own. Whoever leads it taps 🔥 › 🔑 „Als Gastgeber anmelden" and enters the password: that opens a new session; once you have said whose songs the evening has, its QR code shows. The others join by scanning it (later on: 🔥 › 🔗). Whoever has just scanned it sees their own copy of the code at once, with a hint to let further guests scan it — anyone in the session can show it, so a neighbour can let a latecomer in. Each device then keeps the session in its own storage — reloading, a new tab or the song book reopened from the home screen stay in it — until the host ends it (🏁), a guest leaves it (🚪), or nothing has been heard of it for 12 hours. A device that never scanned a code is in no session, and nobody's evening ever moves its screen; two evenings at the same time never touch each other.

| Button | Position | Function |
|--------|----------|----------|
| 📖 | Top left | Jump to the table of contents (hidden while you follow someone else's live scrolling); on the table of contents, back to the top of its list |
| 🛞 | Top right | Only for a guest who keeps the scrolling: „Scrollen abgeben" — give it up (asked first); the room is then asked who takes over |
| 🔥 | Bottom left | Live scrolling: a badge shows your connection/role at a glance; tap for the details, the login, 🚀 and 🔗 |
| ⚙️ | Bottom right | Settings („Einstellungen"), a menu — full screen, your playlist, chords, colours, fonts, background picture |

They stay up, but for while a song is live-scrolled: then they fade out, and a tap anywhere brings them back, another puts them away.

In the 🔥 dialog:

| Button | Function |
|--------|----------|
| 🎟️ | Outside a session: „Mit Code beitreten" — type the code shown under the session's QR code (case and dashes don't matter) |
| 🔑 | „Als Gastgeber anmelden" (asks for the password once per device), or, in a session, „Gastgeber übernehmen" |
| 🚀 | Host only: start live scrolling on the current song (songs only), or end it, wherever the room is |
| ☑️ | Host only: „Gäste dürfen Lieder wünschen" — whether the guests may wish with their hearts, or only read the host's playlist |
| 🔗 | In a session: show its QR code — scan to join — and below it the session's code, to type in instead |
| 🚪 | Guests: „Singrunde verlassen" — this device leaves the session |
| 🏁 | Host only: „Singrunde beenden" — everyone leaves the session |

Navigate to a song, then tap 🔥 › 🚀 and choose **„Ich selber möchte scrollen"** to scroll it yourself, or **„Ein Gast soll scrollen"** to let someone in the audience take over. In guest mode everyone in the session is asked whether they want to scroll; the first to accept leads, and the rest follow. Within a song, whoever scrolls moves up and down only — the arrow keys and swipes sideways do nothing, so a slip never takes the room to the next song — and has no overview (Esc/O) meanwhile. At the end of a song, they move on themselves: 📖 to the table of contents and a song there, or „Nächstes Lied" on the song's last slide. The room follows them everywhere, and they keep scrolling until the host ends it.

A guest who volunteered keeps the scrolling until they give it up themselves: when the host starts live scrolling again, that guest scrolls right away, and nobody is asked. Footsteps top right (👣, „Scrollen abgeben"), the icon „Ja, ich scrolle" wore when they took it on, are theirs to give it up with; mid-song, everyone else is then asked who takes over, and whoever does goes on from where the room is. A guest whose device has gone quiet loses it once the host ends that live scroll.

While live scrolling, followers are held on the scroller's slide — their own navigation is off. The host and the scroller repeat themselves every two seconds, so whoever opens the song book late, or comes back from a dead spot, catches up by itself. Tap 🔥 › 🚀 „Live-Scrollen beenden" to end it: everyone lands on the table of contents, is told they can navigate freely again, and a guest who scrolled is thanked.

As soon as you are logged in as host, a „Lieder von" dialog asks whose songs the evening has: every Gastgeber is ticked at first; untick whoever is not here tonight and confirm with „OK", and the QR code follows. Every list in the session then shows only the songs that can be played. Guests find the choice behind the „Lieder von" button in the table of contents (and can read it, not change it). Sprache and Genre are the host's too: a language or genre the host picks, every list in the session shows, and that dropdown is greyed out for the guests — so a host who filters just to look something up changes everyone's list. Where the host leaves „Alle", each guest filters on their own. Outside a session, all of it is a plain filter of one's own.

Every song carries a ⭐ — at the right end of its row in the table of contents and under its title on the song's own slide. On any device, no password needed, it puts the song on that device's **playlist**, in the order the stars were set, numbered „1.", „2.", …; it stays on the device until emptied. ⚙️ › „Playlist" lists it: drag a song by its row (with a finger, hold it still a moment first, or drag it by its ⭐; with the keyboard, move it with ↑ ↓, which show once the focus is in its row), take it off with ✕, put the whole list in a random order („Zufällig ordnen"), copy it as text to share or print („Kopieren"), or empty it. So a playlist can be played through alone, or made days ahead of an evening.

A playlist runs once it is started: **„Playlist starten"** goes to its first song, and only then does a song's last slide offer **„Nächstes Lied: «…»"**, below „Ende des Lieds". A song opened from the table of contents just like that offers no way on. At the end of the list „🎉 Playlist fertig" says so, and **„Am Ende der Playlist"** says what comes after it: nothing more („Aufhören"), a button to the table of contents (to pick from the guests' hearts, say), the list again from the top („Playlist wiederholen"), the guests' wishes, most wished first („Meistgewünschte Lieder"), or songs at random among those the table of contents shows („Zufällige Lieder"). „Playlist beenden" stops it.

In a session, the host's playlist is the room's, and on every other device the stars become ❤️. Tap one to wish for the song, tap again to take the wish back; the number beside it is how many devices in the session wish for it right now, so the host can see what the room is in the mood for. Each device keeps its own wishes across a reload; they are counted only within this session and forgotten when it ends or you leave it — next evening starts from none. A guest's own playlist is set aside meanwhile, and is back once the session is over. In 🔥 the host chooses whether **„Gäste dürfen Lieder wünschen"**: if so, everyone's hearts count, the host's playlist among them, one heart each; if not, every device shows the host's playlist as stars with their numbers, and the guests' are only to read. Either way the playlist comes first: the guests' wishes come after it, if the host chose „Meistgewünschte Lieder" for its end, or are picked from the table of contents by hand. Only the host starts and ends the room's playlist; while it runs, a song is played once the live scroll has stayed on its last slide for five seconds, or moved on from there to another song: it keeps its mark, gets a ✓, and is not proposed again. Once the last song on the list is played, everyone in the session is told „🎉 Playlist fertig". „Nächstes Lied" takes whoever may navigate (not a follower) to the next song, the scroller with the room.

There is one host at a time. Another device in the session can take the role over with 🔥 › 🔑 „Gastgeber übernehmen" (and the password) — no need for the old host to hand anything on, which a phone with a flat battery couldn't. The old host stays in the session as a participant, and live scrolling carries on, its scroller included.

The badge on 🔥 shows at a glance who's driving — a filled dot for you, a ring while you follow someone else, amber while waiting for a guest, a strike through it if the connection drops — and a tap opens a dialog spelling it out in words: „Du scrollst live", „Warte auf Gast …", „Gast scrollt", „Du scrollst für alle", „Folgt", „Du bist Gastgeber", „Kein Live-Scrollen aktiv", „Keine Singrunde" or „Keine Verbindung". Outside a session, the tooltip of 🔥 reads „Singrunde starten".

Every role survives a reload: the host stays host, and whoever scrolls or follows is back in place at once.

Default password: `guitar`. Change it with:

```bash
MASTER_PASSWORD=yourpassword ./build
```

The build carries no multiplex credentials. The host's browser generates each session's secret when it logs in, and every device derives the relay channel from it (`sha256(secret)`, `style/sha256.js`) — the relay only checks that the two match.
