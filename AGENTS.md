# AGENTS.md — nimcad

Programmatic B-rep CAD library in Nim on OCCT, plus a live Vulkan viewer.
This file is the entry point; subject handbooks live in `.agents/*.md`.
Read the one for the area you touch before editing.

## Subject handbooks

| File | Read before touching |
|---|---|
| `.agents/occt-binding.md` | OCCT bindings, `src/nimcad/*` kernel wiring |
| `.agents/viewer-camera.md` | camera fit/centering math (`tools/viewcam.nim`) |
| `.agents/viewer-vulkan.md` | swapchain/window/render loop (`tools/vkrender.nim`, `tools/nimcad_view.nim`) |
| `.agents/headless-testing.md` | testing viewer rendering and anything visual |
| `.agents/hard-won-lessons.md` | always; cross-cutting failure history |

Legacy: `AGENTS.md` history for kernel wiring conventions is preserved in
`.agents/occt-binding.md`; `AGENTS_VIEWER.md` documents viewer usage (not
internals).

## Repo layout

- `src/nimcad/*.nim` — CAD API modules (kernel wiring, OCCT bindings).
- `tools/nimcad_view.nim` — live viewer entry point (X11 + Vulkan, windy).
- `tools/vkrender.nim` — raw Vulkan renderer.
- `tools/viewcam.nim` — camera math (fit, perspective centering); unit-testable
  without a window; tests in `tests/viewcam_test.nim`.
- `tests/` — unit tests + `evidence/` for visual ground truth.

## Non-negotiables

1. **Implement only what usage demands.** Stubs are the backlog. No
   speculative features, no API changes without user approval.
2. **Verify before claiming done.** Numbers for geometry (hand-computed
   volumes), screenshots for anything visual, unit tests for math.
3. **Root causes, not workarounds.** A symptom that survives a fix means the
   diagnosis was wrong — go get ground truth (see
   `.agents/headless-testing.md`), don't patch again.
4. `examples/` are the API contract; they must never break.
5. Never push or commit without being asked; never amend published commits.
