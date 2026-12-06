# Deepreach workspace instructions

Implement Deepreach in Godot 4 using typed GDScript. Read GAME_DESIGN.md, TECHNICAL_DESIGN.md, DEVELOPMENT_ROADMAP.md, CLEAN_ROOM.md and ACCEPTANCE_TESTS.md before starting implementation.

Work from this repository in a fresh implementation chat. Keep the cassette, BASIC listing, HTML port, source-analysis history and synced files outside the context. Derive behavior from this project's documents and use original code, names, layouts, art, audio and tests. Record provenance for imported dependencies and original contributions. Document accidental exposure in CLEAN_ROOM.md before continuing with affected work.

Keep simulation testable apart from rendering. Preserve seed reproducibility for the pinned engine and generator version. Route player controls through InputMap. Verify changed behavior against ACCEPTANCE_TESTS.md and record the engine version, seeds and result.
