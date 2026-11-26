---
name: songs-word-export
description: "Write chosen songs of this song book into a Word file (.docx) to print and practise from, chords inline and shaded in the song book's colours. Use when the user asks for a Word file, a printout, Übungsblätter or something „zum Ausdrucken“ or „zum Üben“ of particular songs — e.g. 'erstelle mir eine Word-Datei mit folgenden Liedern', 'mach mir X und Y zum Ausdrucken'. Runs ./word."
---

# Songs into a Word file

`./word` does the work (`lib/word_export.rb`, see „Word export" in `CLAUDE.md` for the layout). This skill is the way from a loosely written list of songs to the finished file.

## 1. Find each song's file

The user names songs the way they say them, not the way the files are named: in Mundart, without the artist, misspelt („lueged vo bärge und tal" is `lueget_vo_baerg_und_tal.md`, „abiglüte am zürisee" is `abiluete_am_zuerisee_-_jakob_spoerri.md`, „gang rüef de bruune" is `gang_rueef_de_bruune.md`).

- `ls content/songs/` and match each name to a file by its title words, ignoring the artist, umlauts (`ä` is `ae` in a file name) and spelling. Grep the H1s (`grep -il '^# .*rose' content/songs/*.md`) where the file name doesn't settle it.
- Ask only when a name matches no file, or two equally well (say, two songs titled „Die Rose"). Don't look in `content/legacy-songs/` unless the user asks for an old song.
- Keep the user's order.

## 2. Write the file

```bash
./word "Lieder zum Üben.docx" lueget_vo_baerg_und_tal stets_in_truure guggisbergerlied
```

Name the file after the request if it suggests one, otherwise „Lieder zum Üben.docx". It goes in the repo root, where `/*.docx` is gitignored: the sandbox lets nothing be written outside the repo (`~/Documents/Gitarre/` is refused), so say where it is and that the user can move it.

## 3. Check it

- `pandoc -t plain "Lieder zum Üben.docx" | head -40` shows the text: the songs, their sections, the chords.
- To see the pages, render them: `soffice --headless --convert-to pdf`, then `pdftoppm -jpeg -r 80` and read the pictures. On this Mac LibreOffice isn't installed, and Quick Look (`qlmanage`) and `open` are blocked by the sandbox. Then say plainly that you didn't look at the pages, and give the user `open "Lieder zum Üben.docx"` to look before printing.

## 4. Tell the user

In their language (German, usually): where the file is; that each song starts on its own page and a stanza never splits, so long songs run on to a second page; that the „Infos über das Lied" and „Spielhinweise" sections are left out; and that in Word the styles „Akkord A" … „Akkord G" recolour every chord of a letter at once. Mention anything in the songs that looked odd (a title spelt differently in the file than in the request).

## Changing the layout

A change the user asks for in the layout (font, size, chords above the line, two columns) goes into `lib/word_export.rb`, with `spec/unit/word_export_spec.rb` updated and `bundle exec rspec` run, and into „Word export" in `CLAUDE.md`, this skill and `README.md` in the same change. A one-off wish for a single printout is still a change to `./word`. Don't patch the generated `.docx` by hand, or the next one won't have it.
