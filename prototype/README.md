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
| Atom, while growing | `↑` `↓` | Make the last bond a wedge or a hash. Press the same key again to clear it. |
| Atom, while growing | `Backspace` | Remove the last letter, then the last bond. |
| Atom | `Space`, a skeleton name, `Enter` | Attach the skeleton by one bond: `␣py`, `␣indole`. Press `Tab` to change which skeleton atom is attached. |
| Atom | A skeleton name, `Enter` | Make the atom one of the skeleton's atoms. `Tab` changes which one. |
| Bond | Click | Cycle single, double, triple. |
| Bond | `↑` `↓` | Make the bond a wedge or a hash. The narrow end is the end nearer the pointer. |
| Bond | Drag | Adjust the bond. The end nearer the pointer follows it, so both the angle and the length change. Everything beyond that end turns with the bond. |
| Bond | `Shift`-drag | The same, but everything beyond keeps its own direction and only shifts. |
| Bond | `←` `→` | Turn the bond by 1°. With `Option`, keep the direction beyond. |
| Bond | `Shift`+`←` `→` | Change the bond length by 1 pt. |
| Inside a ring | Click | Add or remove the alternating double bonds. |
| Atom or bond | `Delete` | Erase it. |
| Molecule | `Option`-drag | Duplicate it. |
| Molecule | `Command`-drag | Move it. |
| Anywhere | `Command`+`Z`, `Esc` | Undo. Cancel the current input. |

Only `Enter` commits typed input. A replacement that the valence cannot carry is applied and drawn in red.

## Not decided yet

- Selection and alignment.

## Not in the prototype

Reaction arrows, scheme layout, export, and real structures behind abbreviations such as `OMe` and `Boc`. Those belong to the Swift app.
