# Drawing prototype

`draw.html` is a throwaway browser prototype of the drawing method that replaces the stroke-recognition engine. It exists to settle how drawing feels before the Swift app is rewritten. It is not the product.

Open `draw.html` in a browser. It has no dependencies and no build step.

## Why it exists

The Phase 0 app guessed intent from freehand mouse strokes. Two rewrites of the recognizer still felt hard to draw with. This prototype removes guessing: where you point decides what happens, and a preview shows the result before you commit.

## Grammar

| Where | Action | Result |
| --- | --- | --- |
| Empty canvas | Click | Place the previewed ring. The default is benzene. |
| Empty canvas | Type a skeleton name, then click or press `Enter` | Place `benzene`, `py`, `pyrrole`, `furan`, `thiophene`, `imidazole`, `naph`, `indole`, or `quinoline`. |
| Empty canvas | Drag | Lay a zigzag chain. |
| Beside a bond | Click | Fuse the previewed ring onto that bond. |
| Anywhere | `3` to `8` | Set the ring size. The size stays until you change it. Press `6` again to switch between benzene and cyclohexane. |
| Atom | Drag | Pull bonds along fixed 120° directions. Move back to remove them. |
| Atom | Click, move, click | The same as a drag, without holding the button. Each click commits and continues from the new end. Click again without moving, or press `Esc`, to stop. |
| Atom | Type letters, `Enter` | Replace the atom: `n`, `o`, `ome`, `cooh`. |
| Atom | `Space`, optional letters, `Enter` | Grow one single bond per `Space`. The letters label the last atom: `␣ome`, `␣␣oh`. |
| Atom | `=` or `#` in place of `Space` | Grow a double or triple bond: `=o`, `␣#n`. |
| Atom, while growing | `←` `→` | Turn the last bond to the next open direction. |
| Atom, while growing | `Backspace` | Remove the last letter, then the last bond. |
| Bond | Click | Cycle single, double, triple. |
| Inside a ring | Click | Add or remove the alternating double bonds. |
| Atom or bond | `Delete` | Erase it. |
| Molecule | `Option`-drag | Duplicate it. |
| Molecule | `Command`-drag | Move it. |
| Anywhere | `Command`+`Z`, `Esc` | Undo. Cancel the current input. |

Only `Enter` commits typed input. A replacement that the valence cannot carry is applied and drawn in red.

## Not decided yet

- How to attach a named skeleton to an existing atom.
- How to enter wedge and hash bonds.
- Selection and alignment.

## Not in the prototype

Stereo bonds, reaction arrows, scheme layout, export, and real structures behind abbreviations such as `OMe` and `Boc`. Those belong to the Swift app.
