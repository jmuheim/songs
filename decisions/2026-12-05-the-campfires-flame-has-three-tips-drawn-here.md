## 2026-12-05 — The campfire's flame has three tips, drawn here

**Context:** 🔥 (the live-scroll button, and the line under the QR code) wears Tabler's `campfire` icon. Its flame is a single rounded shape with one tip, and at the size of a corner button it read as a drop of water over two logs rather than a fire.

**Decision:** The flame in `icon-campfire` (`style/icons/icons.svg`) is our own path: the same round base and the same logs, with three tips, a tall one in the middle and a smaller one either side. Tabler's logs stay as they come. It is the one icon in the sprite whose path is not Tabler's.

**Reasoning:** Tabler has no campfire with a forked flame; its `flame` icon has two tips but is drawn to fill the whole 24-unit box, so it could only sit over the logs scaled down, with a thinner stroke than every other icon. A two-tip flame drawn here was tried as well and reads as fire too; three tips look most like one at both 48 px and the 1.25em beside words. The path keeps Tabler's grid, stroke width and round joins, so it sits with the other icons. See [the controls wear SVG icons, not emoji](2026-12-02-the-controls-wear-svg-icons-not-emoji.md).
