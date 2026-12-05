# Agent notes for Unreel

## UI design: always show options visually

For any UI design work (screens, icons, colours, type, layout), don't
describe options in text or show local screenshots only. Make a hosted
HTML page that shows each option side by side, at real size and in context
(for example, icons on a home screen, screens in a phone frame), and share
the link. Wait for the user to pick before building it into the app.

## Design direction

- Minimal and editorial, after sydopia.com, following the system
  appearance: ink `#141411` on bone `#F7F4EC` (the app icon's colour) by
  day, cream `#FFFFF9` on warm near-black `#161512` by night. Flat colour,
  no texture. Lots of empty space. Colour comes from content (app icons),
  not from the UI.
- Type: Helvetica Neue for text, a wide lowercase wordmark ("unreel", also
  the home screen name), a wide uppercase style for small labels, and the
  system serif only where a single sentence earns it.
- No decorative accents, glows, badges or taglines unless asked.

## Project basics

- Site rules live in `Unreel/Resources/Rules.json`; the blocker script is
  `Unreel/Resources/Blocker.js`. See README for the rule format.
- Debug launch arguments: `-open <platform>`, `-url <url>`,
  `-filters <platform>`, `-probe64 <base64 JS>`, and
  `-feature.<platform>.<id> '<true/>'`.
- Signing lives in `Config/Local.xcconfig` (git-ignored).
