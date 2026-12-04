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
| Empty canvas | Type a skeleton name, then click or press `Return` | Place the skeleton at the pointer. |
| Empty canvas | Drag | Lay a zigzag chain. |
| Beside a bond | Click | When a ring is set, fuse it onto that bond. With a bond set there is no preview and the click does nothing. |
| Beyond a chain end | Click | When a ring is set, place it with the end atom as one corner. With a bond set there is no preview and the click does nothing. |
| Anywhere | `1`, `2` | Set the placement to a single or double bond. The setting stays until changed. |
| Anywhere | `3` `4` `5` `7` `8` | Set a saturated ring of that size. The setting stays until changed. |
| Anywhere | `6` | Set cyclohexane. Pressing `6` again switches between cyclohexane and benzene. |
| Atom | Drag | Pull bonds along the rail directions. Moving back removes them. Reaching another atom bonds to it. |
| Atom | Click, move, click | The same as a drag without holding the button. Each click commits and continues from the new end. A click without movement, or `Esc`, stops. |
| Atom | Letters, `Return` | Replace the atom: `n`, `o`, `ome`, `cooh`. |
| Atom | `Space`, optional letters, `Return` | Grow one single bond per `Space`. The letters label the last atom: `␣ome`, `␣␣oh`. |
| Atom | `=` or `#` in place of `Space` | Grow a double or triple bond: `=o`, `␣#n`. |
| Atom, while growing | `←` `→` | Turn the last bond to the next open direction, counterclockwise or clockwise. |
| Atom, while growing | `↑` `↓` | Make the last bond a wedge or a hash. The same key again clears it. |
| Atom, while growing | `Delete` (Backspace) | Remove the last letter, then the last bond. |
| Atom | `Space`, a skeleton name, `Return` | Attach the skeleton by one bond. `Tab` changes which skeleton atom is attached. |
| Atom | A skeleton name, `Return` | Make the atom one of the skeleton's atoms. `Tab` changes which one. |
| Bond | Click | Cycle single, double, triple. |
| Bond | `↑` `↓` | Make the bond a wedge or a hash. The narrow end is the end nearer the pointer. |
| Bond | Drag | Adjust the bond. The end nearer the pointer follows it, so both the angle and the length change. Everything beyond that end turns with the bond. |
| Bond | `Shift`-drag | The same, but everything beyond keeps its own direction and only shifts. |
| Bond | `←` `→` | Turn the bond by 1°. With `Option`, keep the direction beyond. |
| Bond | `Shift`+`←` `→` | Change the bond length by 1 pt. |
| Inside a ring | Click | Add or remove the alternating double bonds. |
| Atom or bond | `Delete` (Backspace or Forward Delete), with nothing typed | Erase it. |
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
- Skeleton names: `benzene`, `pyridine` or `py`, `pyrrole`, `furan`, `thiophene`, `imidazole`, `naphthalene` or `naph`, `indole`, `quinoline`.

## Geometry

- The bond length `L` is 36 pt. Express structural distances in bond lengths. The prototype uses `L` = 34 px, so scale its structural distances by 36/34.
- Express hit tolerances in screen points and divide them by the zoom factor.
- Rail directions from a new chain atom turn 60° left or right from the previous bond. A chain started on empty canvas uses 30°, 90°, 150°, 210°, 270°, and 330°.
- From an existing atom, the ideal direction comes first: 120° from a single neighbor, the bisector of the largest gap otherwise. With three bonds, the ideal direction mirrors the existing substituent across the outward axis of the other two.
- When the substituent among three bonds sits on that outward axis within 1°, a new single bond makes room: the substituent turns to the outward axis minus 30° and the new bond takes the plus 30° slot, or the assignment that turns the substituent by the smaller amount. On a tie the substituent turns counterclockwise. Everything beyond the substituent turns rigidly and no bond length changes. If the substituent is off the axis or its bond is in a ring, the mirror rule applies and nothing moves.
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
- The state holds the document, the undo history, the placement setting, the hover target, and one mode: idle, pressing, pen, typing on an atom, naming a skeleton, or grabbing a molecule.
- A preview value derived from the state describes everything drawn in the accent color.
- `SynthonApp` translates `NSEvent` into those events and draws the state and the preview. Letters map by key code, so that a Japanese input source does not change them.
- A bond between two molecules merges them. Erasing splits a molecule that falls apart.

## Canvas controls

- Scroll wheel: zoom at the pointer.
- Middle-drag, or hold `Space` and drag: pan. A `Space` tap that starts or extends a bond on an atom is not a pan. Key repeat of `Space` is ignored.
- `Command`+`C`: copy PDF, SVG, PNG, and text. `Command`+`S`: export SVG.

## Reactions and layout

These remain from Phase 0 and are reworked in roadmap Phase 3.

- Dragging the `→` handle at a molecule's right edge creates a reaction arrow and an inherited copy that keeps lineage IDs. The handle takes hit priority over the ring preview.
- Clicking an arrow opens the reagent editor. Arrow length and later positions follow the reagent text.
- Scheme layout moves molecule origins only. A molecule that is not part of a reaction stays where the user put it.

## Visual standard

ACS Document 1996: bond length 36 pt, line width 1.6 pt, double bond spacing 4.8 pt, Helvetica Neue 13 pt. Canvas `#F8FAFC`, ink `#0F172A`, accent `#1D4ED8`, invalid `#DC2626`, reaction diff `#047857`. No toolbar. The floating bar keeps Undo, Redo, Diff, Demo, Export, Clear, and Help.

## Benchmark molecules

These three must be drawable by hand without a wrong result.

1. N-Boc-4-methoxyindole: type `indole`, click; on C4 type `␣ome`; on N type `␣boc`.
2. Heptan-3-one: drag a seven-carbon chain; on C3 type `=o`.
3. trans-4-Aminocyclohexanol with stereo bonds: press `6`, click; on C1 type `␣` `↑` `oh`; on C4 type `␣` `↓` `nh2`.

## Verification

- `swift run SynthonCoreTests` runs the behavior checks, including the cases ported from `prototype/test/regress.js`.
- `swift run SynthonApp --smoke` sends synthetic events through the real view for the three benchmark molecules, exports them, and checks the result.
