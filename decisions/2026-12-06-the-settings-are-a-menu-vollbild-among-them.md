## 2026-12-06 — The settings are a menu, Vollbild among them

**Context:** ⚙️ opened one settings dialog holding the colour scheme and five colour pickers, a list of 20 fonts in two columns, three switches for the chords, and buttons to „Playlist" and „Hintergrund". On a phone held sideways it had to be squeezed to fit. ↕️ had a corner of its own, top right. After a test evening the user wanted the screen quieter, with fewer corner buttons, and the crowded dialog split up.

**Decision:** ⚙️ opens a menu: „Vollbild", „Playlist", „Akkorde", „Farben", „Schriften", „Hintergrund", one under the other, above ⚙️ where it was opened. Each item but „Vollbild" opens a screen of its own, closed by its „OK"; the menu closes first, so the focus returns to ⚙️. „Vollbild" toggles full screen from the menu, and its corner button is gone, so the top right corner is empty.

**Reasoning:**
- **Flat, six items.** The user chose this over grouping „Farben", „Schriften" and „Hintergrund" under a „Darstellung" screen: one level deep, every setting is two taps away.
- **Vollbild is needed rarely.** Once per evening, if at all, while a corner button is on screen all the time. The 🔥 stays in its corner, since it shows the session's state at a glance, which a host needs.
- **Above ⚙️, not in the middle.** A menu that opens where its button is says where it came from. The other dialogs are centred because they don't belong to one button.
- **A screen each, not a dialog with tabs.** Each screen is as small as what it holds: the font list can take the whole height, and nothing had to be squeezed for a phone held sideways any more. The screens are the dialogs the book already has, so their keys, focus and backdrop work as the other dialogs' do.
- **The runway keeps the focus.** The menu closes as the iPhone's Vollbild runway opens, and `screen-reader.js` would have given the focus back to ⚙️ just after the runway had taken it. It now leaves the focus in any open dialog, the runway's `role="dialog"` included.
