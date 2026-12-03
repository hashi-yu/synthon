# Synthon — Phase 0 Specification

## Goal
Build a macOS-only native open-source chemical structure editor (Swift 5.10 + AppKit + CoreGraphics, SPM) with a toolbar-free, mouse-first drawing feel: one-stroke bond/ring drawing, loop-close radial ring selector (Benzene default), right-drag 8-way radial flick menu, ChemDraw-compatible hover hotkeys, reaction-arrow inheritance cloning, scheme Auto Layout, and ACS Document 1996 SVG/PDF export.

## Core Design Principles
- Molecule internal coordinates are deterministic and manual (no spring physics moving atoms).
- Scheme layout outside molecules (arrow length, spacing, downstream positions) uses Auto Layout driven by reagent text widths.
- Three-layer data model from day one: `MoleculeGraph` (local coordinates, branded IDs, `LineageID`, typed `AtomKind`), `ReactionDAG`, and `SchemeLayout`.
- State transitions use explicit enums (`InteractionState`, `StrokePhase`, `StrokePreview`, `RingChoice`, `RadialContext`), never scattered boolean flags.

## Stroke Engine
- A short straight left-drag (10...58pt chord) places exactly one 36pt bond. Starting on an atom, the bond magnetizes to the nearest ideal 120-degree direction (within 20 degrees), then to a 30-degree compass step. It never runs 180 degrees colinear with an existing bond.
- A longer straight left-drag (chord > 58pt) builds an alternating 120-degree zig-zag chain along the snapped drag axis: every bond is 36pt, every vertex turns 60 degrees, and the final vertex snaps to a nearby atom.
- A deliberately curved drag walks the stroke in 36pt steps that must turn 60 degrees from the previous bond. It never continues straight ahead.
- A wound stroke previews as a calm dashed `.formingLoop` ring (`Close loop for rings`) instead of flashing a cut or chain. It becomes a closed loop once winding, closure, and area all pass.
- Loop attachment resolves in this order: start within 10pt of a bond interior fuses that bond; start within 14pt of an atom attaches the ring to that atom in the loop's direction; a closing chord that straddles a bond fuses it; otherwise the ring is standalone.
- A cut requires a straight slash (straightness <= 1.25, deviation <= 12pt, winding < 0.9 rad) that starts outside every atom and crosses a bond interior at more than 30 degrees.
- Clicking an atom without dragging sprouts one 36pt bond in the most open ideal 120-degree direction. A faint ghost bond previews that direction while hovering. A chain of two or more bonds shows a cobalt `Cn` count badge at its tip.

## Mouse Input Specification (MVP: Mouse-Only)
- Left-click on bond: cycle bond order (`1 -> 2 -> 3 -> 1`).
- Left-click on empty canvas: place standard 30-degree single bond.
- Left-click on an existing atom: sprout one 36pt bond at the most open 120-degree direction.
- Left-drag:
  - Short straight path: exactly one 36pt bond, magnetized to 120 degrees.
  - Long straight path: alternating 120-degree zig-zag chain.
  - Free curved path: 120-degree chain that follows the stroke.
  - Closed loop: the instant the loop closes, spawn a cursor-anchored radial ring selector with a 28pt center deadzone.
    - Center (release without moving): Benzene (6-membered aromatic ring).
    - Clockwise 8 directions: NW = 3, N = 4, NE = 5, E = 6, SE = 7, S = 8, SW = 9, W = Cancel.
    - Mouse wheel while selector is open: increment/decrement ring size (3..16).
    - A loop starting on a bond interior fuses the chosen ring onto that bond; a loop starting on an atom attaches the ring to that atom; otherwise it is standalone.
  - Diagonal scribble inside an existing 6-membered ring: aromatize (toggle alternating double bonds).
  - Transverse slash across bond(s): red cut preview -> cleave bond(s).
  - Trace along an existing bond: increment bond order.
- Right-drag: 8-way radial flick menu (anchored at press point, 24pt deadzone):
  - On Atom: N=`O`, NE=`N`, E=`Ph`, SE=`NBoc`, S=`Delete`, SW=`OTBS`, W=`Cl`, NW=`CO2Et`.
  - On Bond: N=`Double`, NE=`Triple`, E=`Fuse 6`, SE=`Fuse Benzene`, S=`Cut`, SW=`Dash`, W=`Wedge`, NW=`Fuse 5`.
  - On Empty: N=`Benzene`, NE=`6-ring`, E=`Reaction Arrow`, SE=`5-ring`, S=`3-ring`, SW=`4-ring`, W=`7-ring`, NW=`Clear Selection`.
- Wheel: cursor-centered zoom (when not adjusting ring size).
- Middle-drag or `Space` + left-drag: canvas pan.
- `Cmd` + left-drag: move whole molecule (or single atom if starting on an atom).
- Hover right edge of molecule -> drag `->` handle: create `ReactionArrow` and an inherited clone preserving `LineageID`s to the right.
- Click above/below a reaction arrow: inline reagent editor (`reagentTop` / `reagentBottom`); arrow length and downstream molecule positions update automatically via `SchemeAutoLayout`.
- Hover + 1-key ChemDraw hotkeys:
  - Atom: `c`, `o`, `n`, `s`, `f`, `l` (Cl), `b` (Br), `p` (Ph), `a` (attach benzene), `5`, `6`, `Delete`/`Backspace`.
  - Bond: `1`, `2`, `3`, `w` (wedge), `d` (dash), `a` (fuse benzene), `5`, `6`, `Delete`/`Backspace`.
- Standard macOS shortcuts: `Cmd+Z` Undo, `Shift+Cmd+Z` Redo, `Cmd+C` copy ACS vector PDF + SVG + PNG to `NSPasteboard`, `Cmd+S` / Save SVG export.

## Visual Standard (ACS Document 1996)
- Crisp drafting paper canvas (`#F8FAFC`), carbon ink (`#0F172A`), drafting cobalt active stroke/ghost (`#1D4ED8`), crimson cut feedback (`#DC2626`), emerald reaction diff accent (`#047857`).
- Standard bond length `36pt` (screen unit), line width `1.6pt`, double bond spacing `4.8pt`, font `Helvetica Neue` `13pt` regular (with implicit hydrogen formatting like `OH`, `NH2`, `HO`, `H2N` oriented cleanly).
- Zero left toolbar. Minimal top floating HUD bar for Undo/Redo, Diff Highlight toggle, Load Demo Scheme, Export SVG, Clear, and Help toggle (`?`).
