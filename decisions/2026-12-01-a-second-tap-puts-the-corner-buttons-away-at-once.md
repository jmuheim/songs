## 2026-12-01 — A second tap puts the corner buttons away at once

**Context:** A tap anywhere brings the faded corner buttons back (see [the corner buttons fade out](2026-10-31-the-corner-buttons-fade-out-and-come-back-on-a-tap.md)), but the only way to get rid of them again was to wait three seconds for them to fade. Someone who had only looked, or had tapped by accident, sat with four emojis over the lyrics until then.

**Decision:** A finger's tap while the buttons are up puts them away at once, the same tap that would have brought them back had they been gone. They go in 0.2 s, as quickly as they come, rather than over the timeout's slow second. A mouse's click still only brings them back.

**Reasoning:**
- **The same gesture both ways.** A tap that shows them and a tap that hides them is a toggle: nothing new to learn, and no spot to remember.
- **Quickly, not slowly.** The slow fade is for buttons going by themselves, unnoticed. Put away on purpose, they should go as fast as they came.
- **Not a tap that does something of its own.** One on a chord, a link, a button or the filter still leaves them as they are, so reading a fingering doesn't put away buttons someone just called up.
- **Not the mouse.** Its next move brings them back anyway (a moving mouse wakes them), so a click that hid them would only make them flicker.
