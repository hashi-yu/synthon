# Synthon specification

Synthon is a macOS-only native chemical structure editor: Swift 5.10, AppKit, CoreGraphics, Swift Package Manager. This document specifies the drawing method. [`ROADMAP.md`](ROADMAP.md) lists what comes after it.

[`prototype/draw.html`](prototype/draw.html) is the reference implementation of this method. Where this document and the prototype disagree on geometry or a threshold, the prototype is correct.

## Principles

- **No guessing.** The pointer position and the key pressed decide the result. No stroke is classified.
- **Preview before commit.** Every action shows its result in the accent color before it changes the document.
- **No lists.** There is no tool palette, template list, or menu of choices. The keyboard writes what a chemist would write.
- **Fixed geometry.** New atoms land only on ideal positions. Existing atoms move only when the user moves them or makes room for a new bond at the same atom, and an adjustment keeps every bond beyond it intact.
- **One meaning per input.** A key or gesture does the same thing every time in the same place.

## Drawing grammar

| Where | Input | Result |
| --- | --- | --- |
| Empty canvas | Click | Place the setting: one bond, or the previewed ring. The default is one single bond. |
| Empty canvas | Type a skeleton name, then click or press `Return` | With no caret, place the skeleton at the pointer. With a caret, the name goes to the caret atom. |
| Empty canvas | Drag | Lay a zigzag chain. |
| Beside a bond | Click | When a ring is set, fuse it onto that bond. With a bond set there is no preview and the click does nothing. |
| Beyond a chain end | Click | When a ring is set, place it with the end atom as one corner. With a bond set there is no preview and the click does nothing. |
| Atom | Click | Place the caret there. It starts no pen. |
| Anywhere, with a caret | Letters | Type into the caret atom, even while the pointer is over another atom. |
| Anywhere, with a caret | `←` `↑` `→` `↓` | Move the caret to the atom that arrow leads to. |
| Anywhere, with a caret | `Esc` | Remove the caret. |
| Atom, with a caret | `Delete`, with nothing typed | Erase the caret atom and move the caret to a former neighbor. |
| Anywhere | `1`, `2` | Set the placement to a single or double bond. The setting stays until changed. |
| Anywhere | `3` `4` `5` `7` `8` | Set a saturated ring of that size. The setting stays until changed. |
| Anywhere | `6` | Set cyclohexane. Pressing `6` again switches between cyclohexane and benzene. |
| Atom | Drag | Pull bonds along the rail directions. Moving back removes them. Reaching another atom bonds to it. A committed drag leaves the caret on the tip. |
| Atom | Letters, `Return` | Replace the atom: `n`, `o`, `ome`, `cooh`. |
| Atom | `Space`, optional letters, `Return` | Grow one single bond per `Space`. The letters label the atom at the run's caret: `␣ome`, `␣␣oh`. |
| Atom | `=` or `#` in place of `Space` | Grow a double or triple bond: `=o`, `␣#n`. When the atom at the run's caret has no free valence, the bond grows from the nearest atom before it that has one. When no atom before it has one, the bond grows from the start atom; the start atom's label is drawn in red. |
| Atom, while growing | `←` `↑` `→` `↓` | Move the run's caret among the run's atoms and its start atom. It never leaves the run. |
| Atom, while growing | `,` `.` | Turn the bond that leads to the run's caret to its next direction. |
| Atom, while growing | `Esc` | Move the run's caret to the start atom and keep the run. With no bond yet, cancel the label. |
| Atom, while growing | `Command`+`Z` | Step back one key: a letter, a bond, a turn, a `Tab`, or a `Delete`. Caret moves are not steps. |
| Atom, while growing | `Delete` (Backspace) | Remove the last letter at the run's caret. With no letters, remove that atom when nothing grows from it; an atom with a branch stays. |
| Atom, while growing | `Return` | Commit the whole run as one undo step. The caret rests on the atom it was on, or on the nearest atom before it with a free valence. |
| Atom | `Space`, a skeleton name, `Return` | Attach the skeleton by one bond. `Tab` changes which skeleton atom is attached. |
| Atom | A skeleton name, `Return` | Make the atom one of the skeleton's atoms. `Tab` changes which one. |
| Bond | Click | Cycle single, double, triple. |
| Bond | Drag | Adjust the bond. The end nearer the pointer follows it, so both the angle and the length change. Everything beyond that end turns with the bond. |
| Bond | `Shift`-drag | The same, but everything beyond keeps its own direction and only shifts. |
| Bond | `,` `.` | Turn the bond under the pointer by 1°. With `Option`, keep the direction beyond. |
| Bond | `Shift`+`,` `.` | Change the bond length by 1 pt. |
| Inside a ring | Click | Add or remove the alternating double bonds. |
| Atom or bond | `Delete` (Backspace or Forward Delete), with nothing typed | Over a bond, erase that bond even when a caret exists. Otherwise erase the caret atom and move the caret to a former neighbor that survives. With no caret, erase the hovered atom. |
| Molecule | `Option`-drag | Duplicate it. |
| Molecule | `Command`-drag | Move it. |
| Anywhere | `Command`+`Z`, `Shift`+`Command`+`Z` | Undo, redo. |
| Anywhere | `Esc` | Cancel the current input. |

Rules that apply across the table:

- With a bond set, empty canvas shows one bond of standard length from the pointer at screen angle -30° and a click places it as a new two-carbon molecule. Beside a bond or beyond a chain end there is no preview and the click does nothing.
- Only `Return` commits typed input. A click elsewhere discards it.
- Letters alone replace. A bond symbol before the letters grows. Case does not matter.
- A replacement that the valence cannot carry is applied and drawn in red.
- A right-click cancels a pen in progress. It does nothing else.
- A typed run is a tree. The caret atom starts it; each new bond names the atom it grows from; the run keeps its own caret. Letters go to the atom at that caret. `Space`, `=`, and `#` grow from it, or from the nearest atom before it that still has a free valence. When no atom before it has one, the bond grows from the start atom; the start atom's label is drawn in red. A run with at least one bond shows a dot on its start atom and a ring on the run's caret. Bare arrows move the run's caret and never leave the run. `Return` commits the whole run as one undo step.
- Undo drops the caret when its atom no longer exists.
- When an erase takes the caret atom, including an atom pruned because its last bond was erased, the caret moves to a former neighbor that survives. With none, the caret goes away.
- A key that changes the document sets the hover target to what is under the pointer, as a pointer move would. A `,` or `.` nudge keeps the nudged bond as the hover target.
- Erase and undo first end a molecule move or bond adjustment in progress, as a release would, so undo takes back that move. A click pressed before such an edit does nothing on release.
- With a caret, typed input goes to the caret atom even while the pointer is over another atom. Pointer movement never removes the caret. Without a caret, typed input goes to the hovered atom. A drag leaves the caret on the atom it reached, so typing continues there.
- A new bond from an atom that already has siblings avoids them by at least 50° and takes the roomiest direction.
- A bond still in the preview already counts against the hydrogen count shown at the atom it grows from.
- `,` and `.` turn the bond that leads to the run's caret. Outside a run they turn the bond under the pointer by 1°; with `Shift` they change its length by 1 pt; with `Option` they keep the direction beyond. The arrow keys no longer turn or resize anything.
- `Tab` on a skeleton name steps through its forms and skips forms that look the same. Anywhere else, `Tab` and `Shift`+`Tab` do nothing, and focus stays on the canvas. The forms are the text label where one exists, then each attachment position in locant order. A position number shows only where the skeleton has a locant table; benzene has none. `ph` comes out as the text `Ph` first. `py`, `naph`, `benzene`, `pyridine`, and `naphthalene` come out as the ring first and offer the text `Py`, `Naph`, or `Ph` after the positions.
- Skeleton names: `benzene`, `pyridine` or `py`, `pyrrole`, `furan`, `thiophene`, `imidazole`, `naphthalene` or `naph`, `indole`, `quinoline`.

## Geometry

- The bond length `L` is 36 pt. Express structural distances in bond lengths. The prototype uses `L` = 34 px, so scale its structural distances by 36/34.
- Express hit tolerances in screen points and divide them by the zoom factor.
- Rail directions from a new chain atom turn 60° left or right from the previous bond. A chain started on empty canvas uses 30°, 90°, 150°, 210°, 270°, and 330°.
- From an existing atom, the ideal direction comes first: 120° from a single neighbor, the bisector of the largest gap otherwise. With three bonds, the ideal direction mirrors the existing substituent across the outward axis of the other two.
- When the substituent among three bonds sits on that outward axis within 1°, a new single bond makes room: the substituent turns to the outward axis minus 30° and the new bond takes the plus 30° slot, or the assignment that turns the substituent by the smaller amount. On a tie the substituent turns counterclockwise. Everything beyond the substituent turns rigidly and no bond length changes. If the substituent is off the axis or its bond is in a ring, the mirror rule applies and nothing moves.
- From an atom, each of the four arrows leads to one bonded neighbor: the assignment of neighbors to arrows with the least total squared angle difference. An arrow left over leads to the bonded neighbor nearest its direction within 75°, or, when none is that close, to the unbonded atom inside a 60° cone with the lowest distance weighted by its angle off the arrow, which may be in another molecule. A typed run uses the same rule over its own atoms and its start atom, and never leaves the run.
- A typed branch avoids the siblings of the atom it grows from by at least 50° and takes the roomiest open direction.
- The pen advances when the pointer is nearer to a candidate than to the tip, and steps back when the pointer is nearer to the previous atom. The prototype's hysteresis values apply.
- A triple bond, and the bond after it, continue straight.
- An adjusted bond locks to a standard value when it comes near: an angle within 4° of a multiple of 15°, or of 120° or 180° from another bond at the pivot, and a length within 4.5 pt of `L`. The bond turns the accent color when the angle is standard, and its moved end shows a dot when the length is. A readout shows the bond angle and the length as a percentage of `L`.
- A ring bond cannot be adjusted, because removing it does not split the molecule. Adjusting the bond that joins a ring to the rest moves the whole ring.

## Labels

A label is a list of tokens, such as `O` `Me`, or `C` `O` `2` `Et`. The tokenizer and its token table are in the prototype. Any typed text becomes a label; there is no closed list of groups.

- A single `N`, `O`, or `S` shows implicit hydrogens from its bonds: `OH`, `NH2`, `NH`.
- Digits render as subscripts.
- When the neighbors lie to the right, the groups reverse: `MeO`, `HO`, `EtO2C`.
- Free valence: `C` 4, `N` 3, `O` 2, `S` 2, `B` 3, `P` 3, `Si` 4, reduced by typed hydrogens. Every other label has 1.

## Architecture

- `SynthonCore` holds all drawing logic as one pure state machine. It takes pointer and key events and the zoom factor, and returns the new state. It has no AppKit dependency.
- The state holds the document, the undo history, the placement setting, the hover target, one caret, and one mode: idle, pressing, pen, a typed run, or naming a skeleton. A held molecule move, copy or bond adjustment is a separate value that can stay live alongside the mode, so typed input does not end it.
- A typed run is `{ atom, text, segs: [{ order, turn, text, from }], cur, hist }`: the start atom, its new label, one segment per new bond, the run's caret, and snapshots for stepping back.
- A preview value derived from the state describes everything drawn in the accent color.
- `SynthonApp` translates `NSEvent` into those events and draws the state and the preview. Letters map by key code, so that a Japanese input source does not change them.
- A bond between two molecules merges them. Erasing splits a molecule that falls apart.

## Canvas controls

- Scroll wheel: zoom at the pointer.
- Middle-drag: pan. Key repeat of `Space` is ignored.
- `Command`+`C`: copy PDF, SVG, PNG, and text. `Command`+`S`: export SVG.

## Reactions and layout

These remain from Phase 0 and are reworked in roadmap Phase 3.

- The `→` handle is drawn, and takes clicks, only while `Shift` is held and the pointer is over that molecule or the handle. While a typed run, a skeleton name, a pen, a molecule move or copy, or a bond adjustment is in progress it is neither drawn nor hit. The hit test returns it only while it is drawn, so it no longer blocks a stamp placed right of a molecule.
- Dragging the `→` handle creates a reaction arrow and an inherited copy that keeps lineage IDs. While it is drawn, the handle takes hit priority over the ring preview.
- Clicking an arrow opens the reagent editor. Arrow length and later positions follow the reagent text.
- Scheme layout moves molecule origins only. A molecule that is not part of a reaction stays where the user put it.

## Visual standard

ACS Document 1996: bond length 36 pt, line width 1.6 pt, double bond spacing 4.8 pt, Helvetica Neue 13 pt. Canvas `#F8FAFC`, ink `#0F172A`, accent `#1D4ED8`, invalid `#DC2626`, reaction diff `#047857`. No toolbar. The floating bar keeps Undo, Redo, Diff, Demo, Export, Clear, and Help.

## Benchmark molecules

These three must be drawable by hand without a wrong result.

1. N-Boc-4-methoxyindole: type `indole`, click; on C4 type `␣ome`; on N type `␣boc`.
2. Heptan-3-one: drag a seven-carbon chain; on C3 type `=o`.
3. 4-Aminocyclohexanol: press `6`, click; on C1 type `␣` `oh`; on C4 type `␣` `nh2`. Stereo bonds are currently unassigned.

## Verification

- `swift run SynthonCoreTests` runs the behavior checks, including the cases ported from `prototype/test/regress.js`.
- `swift run SynthonApp --smoke` sends synthetic events through the real view for the three benchmark molecules, exports them, and checks the result.
