# Roadmap

Synthon is a macOS-native chemical structure editor. The goal is to draw a structure faster and with less hesitation than in ChemDraw, then to build reaction schemes by editing what changes between steps.

Each phase ends when its exit check passes. Later phases are ordered by dependency, not by date.

## Drawing benchmark

Ease of drawing is the product, so it is measured. Ten model molecules cover one drawing feature each. Two measures run on them.

- **Action count.** Each molecule has one scripted input sequence. The benchmark replays it, checks the resulting structure, and counts keystrokes, pointer targets, and drags. It runs without a person, so it runs on every change.
- **Timed run.** A person draws each molecule. The app records the time and the number of corrections: undo, `Esc`, and deletions. Corrections show hesitation and wrong results, which the action count cannot.

A change to the drawing method must not raise an action count without a stated reason. There is no comparison with ChemDraw.

| # | Molecule | Feature |
| --- | --- | --- |
| 1 | Anisole | A ring and one substituent |
| 2 | Aspirin | Ortho substituents, an ester, and an acid |
| 3 | Heptan-3-one | A chain and a carbonyl |
| 4 | N-Boc-4-methoxyindole | A fused heterocycle by name, and a protecting group |
| 5 | trans-4-Aminocyclohexanol | Wedge and hash bonds |
| 6 | Ibuprofen | Branched chains and one stereocenter |
| 7 | Caffeine | A fused heterocycle that has no skeleton name |
| 8 | 4-Phenylpyridine | A ring attached to a ring |
| 9 | Boc-Phe-OMe | An amide, a stereocenter, and two protecting groups |
| 10 | Menthol | Three stereocenters on an aliphatic ring |

## Done

### Phase 0: foundations

Swift package, molecule model with stable IDs, reaction arrows, scheme auto layout, ACS Document 1996 rendering, SVG, PDF, and PNG export.

The first drawing method guessed intent from freehand mouse strokes. Two rewrites of the recognizer still felt hard to draw with, so that method is being removed.

### Phase 0.5: drawing method

A browser prototype, [`prototype/draw.html`](prototype/draw.html), settled a method without guessing. The pointer position decides what happens, a preview shows the result, and the keyboard names atoms, bonds, and skeletons. [`SPEC.md`](SPEC.md) records the grammar.

## Now

### Phase 1: point-and-type in the Swift app

Port the prototype's drawing method to the app and delete the stroke recognizer.

- Hold any typed label on an atom, such as `OMe`, `COOH`, and `Boc`.
- Move all interaction logic into `SynthonCore` as one state machine driven by pointer and key events.
- Reduce the AppKit view to event translation and drawing.
- Delete the stroke classifier, both radial menus, and the hover hotkeys.
- Port the prototype's behavior checks to `SynthonCoreTests`.
- Add the action-count benchmark on the state machine: a command that replays the ten scripted molecules and prints the counts. Its first run sets the baseline.

Exit check: the ported checks pass, the benchmark replays all ten molecules to the correct structure, and the three molecules in `SPEC.md` can be drawn in the app by hand without a wrong result.

## Next

### Phase 2: complete drawing

- Selection, and alignment by typed commands such as `center`.
- Abbreviations that expand to real atoms and fold back, such as `Boc` and `OTBS`.
- More skeleton names, and attachment by position number, such as `␣py3`.
- Charges, more elements, and moving a single atom.
- Copy and paste of structures inside the app.
- Trackpad input: two-finger pan and pinch zoom.
- The timed run: a benchmark mode in the app that shows each model molecule, detects when the drawing matches, and records time and corrections.

Exit check: a timed run of all ten molecules finishes with no wrong result, no action count is above its Phase 1 baseline, and a week of real drawing work needs no fallback to ChemDraw for a single molecule.

### Phase 3: draw by change

- Pull a reaction arrow from a molecule to get an inherited copy, then edit only what changes.
- Highlight formed and broken bonds between steps.
- Edit a shared skeleton once and update the later steps.
- Curly arrows that produce the next intermediate.
- Reagent text that sets the arrow length, automatic spacing, and compound numbering.

Phase 0 already has the arrow handle, inherited copies, and auto layout. This phase reworks them on the new drawing method.

Exit check: a five-step synthetic route can be built without redrawing a molecule.

### Phase 4: files and interchange

- A readable native file format with save and open.
- SMILES and Molfile import and export.
- CDXML export, then import, so that a drawing opens in ChemDraw.
- Drag and drop of molecules to other apps.
- Journal presets: ACS, RSC, and Angewandte.

Exit check: a scheme drawn in Synthon opens in ChemDraw and stays editable.

### Phase 5: release

- A signed and notarized app bundle.
- A menu command that files a GitHub issue with the current drawing attached.
- User documentation and a short tutorial.

Exit check: a chemist who has not seen the project installs the app and draws the three benchmark molecules from the tutorial alone.

## Not planned

- Windows and Linux builds. The app is macOS-native by decision.
- Freehand stroke recognition with a mouse. It was tried and removed.
- Tool palettes, template lists, and radial menus.
