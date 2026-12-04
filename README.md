# Synthon

A macOS-native chemical structure editor built with Swift, AppKit, and CoreGraphics. There is no left toolbar: the pointer decides what happens, the keyboard writes the atom, bond, or skeleton, and a preview shows the result before it changes the document.

## Requirements

- macOS 13 or later
- Swift 5.10 toolchain (Command Line Tools are enough)

## Build and run

```sh
swift build
swift run SynthonApp
swift run SynthonApp --demo        # open with the Suzuki demo
```

## Verify

```sh
swift run SynthonCoreTests         # behavioral suite; exits non-zero on failure
swift run SynthonApp --smoke       # draws the three benchmark molecules through real view events
```

Command Line Tools on macOS do not ship XCTest, so the behavioral suite is an executable target rather than an XCTest bundle. It prints every case and fails the process when any assertion fails. The smoke run sends synthetic mouse and key events to a real `CanvasNSView`, then exports SVG, PDF, and PNG and checks atoms, labels, bond orders, and stereo.

## Interactions

- Empty canvas, click: place the setting, one bond or the previewed ring. The default is one single bond at screen angle -30°.
- Empty canvas, type a skeleton name then click or `Return`: place the skeleton.
- Empty canvas, drag: lay a zigzag chain.
- Beside a bond, click: with a ring set, fuse it onto that bond. With a bond set there is no preview and the click does nothing.
- Beyond a chain end, click: with a ring set, place it with the end atom as one corner. With a bond set there is no preview and the click does nothing.
- `1`, `2`: set a single or double bond. `3` `4` `5` `7` `8`: set a saturated ring of that size. `6` sets cyclohexane, and `6` again switches between cyclohexane and benzene. The setting stays until changed.
- Atom with two skeleton bonds and a substituent on the outward axis, then `Space`: the substituent turns 30° aside and the new bond takes the other 30° slot. Everything beyond the substituent turns with it, and one undo reverses both.
- Atom, drag: pull bonds along the rail directions. Move back to remove them.
- Atom, click then move then click: the same as a drag without holding the button. A click without movement, or `Esc`, stops.
- Atom, letters then `Return`: replace the atom (`n`, `o`, `ome`, `cooh`).
- Atom, `Space` then optional letters then `Return`: grow one single bond per `Space`. The letters label the last atom (`␣ome`, `␣␣oh`).
- Atom, `=` or `#` instead of `Space`: grow a double or triple bond (`=o`, `␣#n`).
- While growing, `←` `→`: turn the last bond to the next open direction.
- While growing, `↑` `↓`: make the last bond a wedge or a hash. The same key again clears it.
- While growing, `Delete`: remove the last letter, then the last bond.
- Atom, `Space` then a skeleton name then `Return`: attach the skeleton by one bond. `Tab` changes which skeleton atom is attached.
- Atom, a skeleton name then `Return`: make the atom one of the skeleton's atoms. `Tab` changes which one.
- Bond, click: cycle single, double, triple.
- Bond, `↑` `↓`: wedge or hash. The narrow end is the end nearer the pointer.
- Bond, drag: adjust it. The end nearer the pointer follows it, so both the angle and the length change. Everything beyond turns with the bond.
- Bond, `Shift`-drag: the same, but everything beyond keeps its own direction and only shifts.
- Bond, `←` `→`: turn the bond by 1°. With `Option`, keep the direction beyond.
- Bond, `Shift`+`←` `→`: change the bond length by 1 pt.
- Inside a ring, click: add or remove the alternating double bonds.
- Atom or bond, `Delete` with nothing typed: erase it.
- Molecule, `Option`-drag: duplicate it. `Command`-drag: move it.
- Drag the `→` handle: create a reaction step. Click an arrow to edit its reagents.
- `Command`+`Z` / `Shift`+`Command`+`Z`: undo / redo. `Esc`: cancel the current input.
- Scroll wheel: zoom at the pointer. Middle-drag, or hold `Space` and drag: pan.
- `Command`+`C`: copy PDF, SVG, PNG, and text. `Command`+`S`: export SVG.

Only `Return` commits typed input. A click elsewhere discards it. A replacement the valence cannot carry is applied and drawn in red. A right-click cancels a pen and does nothing else.

## Layout

```
Sources/SynthonCore/Model       IDs, geometry, atoms, bonds, molecules, reactions, engine
Sources/SynthonCore/Editor      pure point-and-type state machine, preview, skeletons
Sources/SynthonCore/Layout      reagent-driven scheme auto layout
Sources/SynthonCore/Export      ACS SVG export
Sources/SynthonApp              AppKit canvas, renderer, HUD, clipboard export, smoke run
Sources/SynthonCoreTests        executable behavioral suite and prototype regression cases
```

The core is pure Swift and Foundation, with no AppKit dependency. Molecule local coordinates are never moved by scheme layout; only molecule origins change. A molecule that is not part of a reaction stays where the user placed it.
