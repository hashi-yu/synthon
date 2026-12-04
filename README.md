# Synthon

A macOS-native chemical structure editor built with Swift, AppKit, and CoreGraphics. Phase 0 is a mouse-first drafting surface with no left toolbar: draw bonds and rings in one stroke, close a loop for the ring selector, right-drag for a radial menu, and export ACS Document 1996 SVG and PDF.

## Status

The drawing method is being redesigned. The stroke-recognition interactions described below are being replaced by a point-and-type method. Try the current direction in [`prototype/draw.html`](prototype/draw.html) and read its grammar in [`prototype/README.md`](prototype/README.md). `SPEC.md` and the Swift sources still describe the previous method.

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
swift run SynthonApp --smoke      # writes and validates SVG, PDF, and PNG
```

Command Line Tools on macOS do not ship XCTest, so the behavioral suite is an executable target rather than an XCTest bundle. It prints every case and fails the process when any assertion fails.

## Interactions

- Click a bond: cycle `1 → 2 → 3 → 1`.
- Click empty canvas: place a standard 30° bond.
- Click an atom: sprout one 36pt bond at the most open 120° direction.
- Drag: a short straight drag places one bond, a long straight drag builds a 120° zig-zag chain, and a curved drag follows the stroke in 120° steps. Close a loop to open the cursor-anchored ring selector.
- Ring selector: release in the center for benzene, pull clockwise for `3` through `9`, pull west to cancel, scroll to resize `3...16`. Starting on a bond fuses the ring; starting on an atom attaches it to that atom.
- Scribble inside a six-ring: toggle aromatic bonds.
- Slash across a bond: cut it and split disconnected components.
- Trace along a bond: cycle bond order.
- Right-drag: context radial menu for atom, bond, or empty canvas.
- Wheel: zoom at the cursor, or resize an open ring selector.
- Middle-drag or Space + left-drag: pan.
- Cmd + left-drag: move a molecule, or a single atom when starting on one.
- Drag the `→` handle: create a reaction step by cloning lineage IDs.
- Click an arrow: edit reagents in a popover; arrow length and downstream positions update live.
- Hover an atom or bond, then use `c o n s f l b p a 5 6 1 2 3 w d Delete`.
- `Cmd+Z` / `Shift+Cmd+Z`: undo / redo. `Cmd+C`: copy PDF, SVG, PNG, and text. `Cmd+S`: export SVG.

## Layout

```
Sources/SynthonCore/Model       IDs, geometry, atoms, bonds, molecules, reactions, engine
Sources/SynthonCore/Recognition hit targets, stroke classifier, radial sessions
Sources/SynthonCore/Layout      reagent-driven scheme auto layout
Sources/SynthonCore/Export      ACS SVG export
Sources/SynthonApp              AppKit canvas, renderer, HUD, clipboard export
Sources/SynthonCoreTests        executable behavioral suite
```

The core is pure Swift and Foundation, with no AppKit dependency. Molecule local coordinates are never moved by scheme layout; only molecule origins change.
