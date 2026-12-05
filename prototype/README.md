# Drawing prototype

`draw.html` is a throwaway browser prototype of the drawing method that replaces the stroke-recognition engine. It exists to settle how drawing feels before the Swift app is rewritten. It is not the product.

Open `draw.html` in a browser. It has no dependencies and no build step.

## Why it exists

The Phase 0 app guessed intent from freehand mouse strokes. Two rewrites of the recognizer still felt hard to draw with. This prototype removes guessing: where you point decides what happens, and a preview shows the result before you commit.

## Grammar

| Where | Action | Result |
| --- | --- | --- |
| Empty canvas | Click | Place the setting: one bond, or the previewed ring. The default is one single bond. |
| Empty canvas | Type a skeleton name, then click or press `Enter` | With no caret, place `benzene`, `py`, `pyrrole`, `furan`, `thiophene`, `imidazole`, `naph`, `indole`, or `quinoline` at the pointer. With a caret, the name goes to the caret atom. |
| Empty canvas | Drag | Lay a zigzag chain. |
| Beside a bond | Click | When a ring is set, fuse it onto that bond. With a bond set there is no preview and the click does nothing. |
| Beyond a chain end | Click | When a ring is set, place it with the end atom as one corner. With a bond set there is no preview and the click does nothing. |
| Atom | Click | Place the caret there. It starts no pen. |
| Anywhere, with a caret | Letters | Type into the caret atom, even while the pointer is over another atom. |
| Anywhere, with a caret | `←` `↑` `→` `↓` | Move the caret to the atom that arrow leads to. |
| Anywhere, with a caret | `Esc` | Remove the caret. |
| Atom, with a caret | `Delete`, with nothing typed | Erase the caret atom and move the caret to a former neighbor. |
| Anywhere | `1`, `2` | Set a single or double bond. The setting stays until you change it. |
| Anywhere | `3` `4` `5` `7` `8` | Set a saturated ring of that size. |
| Anywhere | `6` | Set cyclohexane. Press `6` again to switch between cyclohexane and benzene. |
| Atom | Drag | Pull bonds along the rail directions. Move back to remove them. A committed drag leaves the caret on the tip. |
| Atom | Type letters, `Enter` | Replace the atom: `n`, `o`, `ome`, `cooh`. |
| Atom | `Space`, optional letters, `Enter` | Grow one single bond per `Space`. The letters label the atom at the run's caret: `␣ome`, `␣␣oh`. |
| Atom | `=` or `#` in place of `Space` | Grow a double or triple bond: `=o`, `␣#n`. When the atom at the run's caret has no free valence, the bond grows from the nearest atom before it that has one. When no atom before it has one, the bond grows from the start atom; the start atom's label is drawn in red. |
| Atom, while growing | `←` `↑` `→` `↓` | Move the run's caret among the run's atoms and its start atom. It never leaves the run. |
| Atom, while growing | `,` `.` | Turn the bond that leads to the run's caret. |
| Atom, while growing | `Esc` | Move the run's caret to the start atom and keep the run. With no bond yet, cancel the label. |
| Atom, while growing | `Command`+`Z` | Step back one key: a letter, a bond, a turn, a `Tab`, or a `Delete`. |
| Atom, while growing | `Backspace` | Remove the last letter at the run's caret. With no letters, remove that atom when nothing grows from it; an atom with a branch stays. |
| Atom, while growing | `Enter` | Commit the whole run as one undo step. The caret rests on the atom it was on, or on the nearest atom before it with a free valence. |
| Atom | `Space`, a skeleton name, `Enter` | Attach the skeleton by one bond: `␣py`, `␣indole`. Press `Tab` to change which skeleton atom is attached. |
| Atom | A skeleton name, `Enter` | Make the atom one of the skeleton's atoms. `Tab` changes which one. |
| Bond | Click | Cycle single, double, triple. |
| Bond | Drag | Adjust the bond. The end nearer the pointer follows it, so both the angle and the length change. Everything beyond that end turns with the bond. |
| Bond | `Shift`-drag | The same, but everything beyond keeps its own direction and only shifts. |
| Bond | `,` `.` | Turn the bond under the pointer by 1°. With `Option`, keep the direction beyond. |
| Bond | `Shift`+`,` `.` | Change the bond length by 1 pt. |
| Inside a ring | Click | Add or remove the alternating double bonds. |
| Atom or bond | `Delete` | With nothing typed: over a bond, erase that bond even when a caret exists. Otherwise erase the caret atom and move the caret to a former neighbor that survives. With no caret, erase the hovered atom. |
| Molecule | `Option`-drag | Duplicate it. |
| Molecule | `Command`-drag | Move it. |
| Anywhere | `Command`+`Z`, `Esc` | Undo. Cancel the current input. |

Only `Enter` commits typed input. A replacement that the valence cannot carry is applied and drawn in red. With a bond set, an empty-canvas click places one standard bond from the pointer at screen angle -30°.

With a caret, typing goes to the caret atom even while the pointer is over another atom. Pointer movement never removes the caret. Without a caret, typing goes to the hovered atom. A drag leaves the caret on the atom it reached, so typing continues there. A typed run is a tree: the caret atom starts it, each new bond names the atom it grows from, and the run keeps its own caret. A run with at least one bond shows a dot on its start atom and a ring on the run's caret. Bare arrows move that caret with the document's rule and never leave the run. Undo drops the caret when its atom no longer exists. When an erase takes the caret atom, including an atom pruned because its last bond was erased, the caret moves to a former neighbor that survives; with none, it goes away. A key that changes the document sets the hover target to what is under the pointer, except that a `,` or `.` nudge keeps the nudged bond. Erase and undo first end a molecule move or bond adjustment in progress, as a release would, so undo takes back that move. A click pressed before such an edit does nothing on release. A bond still in the preview already counts against the hydrogen count shown at its atom.

`Tab` on a skeleton name steps through its forms and skips forms that look the same. Anywhere else, `Tab` and `Shift`+`Tab` do nothing, and focus stays on the canvas. The forms are the text label where one exists, then each attachment position in locant order. A position number shows only where the skeleton has a locant table; benzene has none. `ph` comes out as the text `Ph` first. `py`, `naph`, `benzene`, `pyridine`, and `naphthalene` come out as the ring first and offer the text `Py`, `Naph`, or `Ph` after the positions.

When an atom already holds two skeleton bonds and one substituent on the outward axis, growing another bond turns the substituent to one side and puts the new bond on the other. Everything beyond the substituent turns with it. A typed branch avoids its siblings by at least 50° and takes the roomiest open direction.

## Not decided yet

- Selection and alignment.

## Not in the prototype

Reaction arrows, scheme layout, export, and real structures behind abbreviations such as `OMe` and `Boc`. Those belong to the Swift app.
