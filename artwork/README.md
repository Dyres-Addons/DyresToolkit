# Dyre's Toolkit logo

Original vector artwork: a heavy gold gear whose dark hub shows a fine layout
grid crossed by red center lines (the toolkit's grid), on a rich dark-brown
background. It shares its frame and colors with the other Dyre's logos. The
design has no font or external-image dependencies.

- `dyres-toolkit-logo.svg`: editable, resolution-independent source.
- `dyres-toolkit-logo.png`: 1024 x 1024 PNG master.
- `dyres-toolkit-logo-512.png`: 512 x 512 PNG for square project images.

The PNGs are rendered from the SVG with headless Chrome, for example:

```sh
chrome --headless=new --hide-scrollbars --window-size=1024,1024 --force-device-scale-factor=0.5 --screenshot=dyres-toolkit-logo-512.png dyres-toolkit-logo.svg
```

Use these files for project pages and distribution branding. Keep this
directory out of the runtime release ZIP; the TOC uses a built-in client icon
(INV_Misc_Wrench_01).

## Screenshots

In-game captures by the author on WoW: Forever, in `screenshots/` (listing
titles and captions are in docs/CURSEFORGE_LISTING.md).

- `screenshots/layout-mode.jpg` (2026-11-27; the main gallery image): layout
  mode with the grid and red center lines, and the outlines of Dyre's Threat
  and Combat Tools, Dyre's Shields Up, Dyre's Buff Reminders, Dyre's Debuff
  Tracker, and Warlock Tools Forever. Taken before 2.20.0: the outlines have
  the old long labels, and two of them run into each other near the shard
  counter (2.20.0's short labels fixed that). Retake it.
- `screenshots/stones-bar-row.png` and `screenshots/stones-bar-column.png`
  (2026-11-27): the unlocked Stones bar as a row, then as a column with the
  arrow's tooltip "Switch between a row and a column." Both have the old long
  label (before 2.20.0). The column shot is also in Warlock Tools Forever's
  gallery.
- `screenshots/minimap-menu.png` (2026-11-27): the minimap button's menu
  while unlocked (Lock frames, Show the grid, Snap to the grid, Settings, and
  each Dyre's AddOn).
- `screenshots/minimap-tooltip.png` (2026-11-27; extra): the minimap
  button's tooltip (left-click unlock, right-click menu).
- `screenshots/settings-home.png` (2026-11-27): the Dyre's AddOns page:
  Unlock frames, the grid, Minimap button, Welcome messages, the Open button
  for threat and tank tools, and the profile rows (Copy settings from,
  Export, Import). It shows no "Profile in use" row (named profiles,
  2.19.0); retake it if that release came first.

Retake a screenshot when the feature it shows changes visibly.
