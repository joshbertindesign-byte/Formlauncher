# Printable operator bar code tags (owner, 8 Dec 2026)

Status: **Roadmap item, not started.** Owner calls it a test of what should in theory be a simple feature: if it goes smoothly it shows how cheaply small floor features can be added; if it does not, it shows where the real friction is. Generic: no company names, part numbers or plant geometry.

## What the owner asked for

Printable bar code tags for operators, for (1) fast log in and (2) fast information import into forms.

## Idea in plain words

1. A page prints a card or sticker per operator: name and a bar code that holds the operator's id.
2. On a terminal, scanning the tag with a bar code scanner signs that operator in (fills the Operator field in the Goal Tracker's current-rack box, and on the production forms).
3. The same page can print tags for other things a form asks for repeatedly (line, shift, a common comment, a part and length) so a form is filled by scanning instead of typing.

## Why it should be simple

- Most USB bar code scanners act as a keyboard: they type the code and press Enter. The terminal needs no driver and no new program; a page only has to listen for a fast burst of characters ending in Enter.
- A bar code can be drawn by the page itself (Code 128 is a few dozen lines), so it needs no library and no internet, and it prints from the browser.
- The operator list already exists in the data (names the Goal Tracker has seen, the ERP user names). A small file on the share can hold operator id, name, and an optional tag colour.

## Decisions and unknowns to settle first

| Question | Why it matters |
|---|---|
| Do the line terminals have bar code scanners, and are they "keyboard" type? | **Answered 8 Dec 2026: terminals can have scanners, the plant owns some already.** Still to confirm on the first one: that it types the code and sends Enter. |
| What id goes on the tag? An ERP user name, a number the plant already uses, or a new short id kept in a file on the share | Must be stable and never reused. A new short id is the safest. |
| Is a tag only a name shortcut, or a proof of identity? | A printed tag can be copied or lent. Plan: **it selects who is working; it does not authenticate.** Admin and supervisor views keep their own gate. |
| What happens on a shared terminal when two operators scan in a row? | Plan: the latest scan is the current operator, shown in the header, with a one-click sign out. |
| Which forms and fields get scan-fill first? | Plan: operator first, then line. Part and rack fields later, because the rack label already carries a number the ERP knows. |
| Tag size and paper | Card, sticker sheet or lanyard badge. Decide from what the plant can print. |

## Suggested first slice (the test)

- A print page `operator-tags.html` in the GoalTracker folder: reads or edits the operator list, prints a sheet of tags (Code 128, one per operator, large enough for a cheap scanner).
- A small shared script (the same way `tracker-common.js` is shared) that listens for scanner input anywhere on a page, ignores normal typing, and offers the scanned id to the page.
- Wire it to the Operator box in the Goal Tracker only. Prove it on one terminal with a real scanner.
- Done = an operator scans a tag and the current-rack Operator field fills and saves without touching the keyboard, on the real terminal, and a wrong or unknown tag says so in plain words.

## Later (only if the test goes well)

- The needs form and production forms accept the same scans.
- Tags for lines and shifts.
- Tag usage written to a small log (who signed in at which terminal, when) if the owner wants it. That is personal data about named people, so it needs the owner's decision before it exists.

## Risks

- Scanner settings differ (some add a prefix, some do not send Enter). The listener must be forgiving and show what it received when a code is not understood.
- Printed codes that are too small or on glossy paper scan poorly. Print a test sheet first.
- Keep the operator list on the share, never in the repository.
