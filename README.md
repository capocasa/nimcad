# nimcad

Programmatic B-rep CAD in Nim, built on the Open CASCADE (OCCT) kernel.
Models are plain Nim programs — an algebra of solids you compose with
`+`, `-`, fillets, holes and selectors — with a live Vulkan preview
viewer that updates as you edit.

**Status:** early development. The API surface is designed and stubbed;
kernel wiring lands as usage demands (see `AGENTS.md`).

## Requirements

- Linux, X11 (Wayland via XWayland works)
- Nim 2.4.0+
- OCCT 7.9+ dev packages (`/usr/include/opencascade`) — see `VENDOR.md`
- Vulkan loader (`libvulkan.so.1`) and any Vulkan 1.1-capable GPU or
  software driver (lavapipe works)
- `glslc` (from shaderc) for viewer shader compilation
- Nimble packages: `windy`, `vk14`, `vmath` (installed automatically
  by nimble on first build)

## Building a model

A model is a Nim script that builds a `Shape` and exports or previews it:

```nim
# mymodel.nim
import nimcad

proc bracket() =
  var body = box(80, 60, 10)
  body += pos(0, 0, 0) * cylinder(20, 40, alignZ = aMin)
  body -= pos(0, 0, -5) * cylinder(12, 50, alignZ = aMin)
  body = body.fillet(3.0, body.edges.filterBy(axisZ()))
  body.exportStep("bracket.step")

when isMainModule:
  bracket()
```

```sh
nim cpp --mm:arc --path:src -r mymodel.nim
```

See `examples/plate.nim` for a model exercising most of the API.

## Live preview viewer

The viewer opens a window on your model's mesh and keeps it up to date:
edit the model file, and the new geometry appears — same camera, no
manual reload.

```sh
# one-time: compile the viewer's shaders
glslc tools/shaders/tri.vert -o tools/shaders/tri.vert.spv
glslc tools/shaders/tri.frag  -o tools/shaders/tri.frag.spv

# build the viewer (nimble resolves the windy/vk14 packages)
nim cpp --mm:arc --path:src tools/nimcad_view.nim

# run it on a model
./tools/nimcad_view mymodel.nim
```

Your model drops its tessellated mesh into the preview cache by calling
`writePreview()` on a `Shape` (see `examples/live_demo.nim`). The viewer
watches that file (`NIMCAD_CACHE` env var, default
`~/.cache/nimcad/preview.tri`), rebuilds and reruns your model in the
background when the file's mtime changes, and atomically swaps the new
mesh in.

### Viewer controls

| Input                    | Action                                    |
|--------------------------|-------------------------------------------|
| Left-drag                | Orbit around the focal point (continuous, past the poles) |
| Arrow keys               | Orbit around the focal point              |
| Alt + arrow key          | Toggle continuous rotation in that direction; press again to stop |
| Mouse wheel              | Zoom in / out                             |
| Ctrl + arrow keys        | Zoom in / out                             |
| `-` / `=`                | Zoom out / in, one step (repeat when held) |
| `1`                      | Isometric view                            |
| `2` / `3`                | Front / rear view                         |
| `4` / `5`                | Top / bottom view                         |
| `6` / `7`                | Left / right view                         |
| `0`                      | Fit to screen                             |

The focal point is the model's bounding-box center, computed once when
the viewer starts. Orbits and zooms happen around it; reloading a
changed model never resets your camera. There is deliberately no other
UI (file loading, settings, etc.) yet.

## Headless rendering

Render a PNG without a window:

```nim
import nimcad
let s = box(10, 20, 30)
s.render("box.png")   # shaded, software-rasterized
```

## Repo layout

- `src/nimcad/` — the API modules (primitives, booleans, selectors,
  features, placement, io, render, preview)
- `examples/` — example models; `examples/plate.nim` is the API contract
- `tools/` — live viewer (`nimcad_view.nim`, `vkrender.nim`, shaders)
- `tests/` — kernel wiring tests, one per wired proc, plus viewer
  verification evidence in `tests/evidence/`
- `AGENTS.md` — implementation conventions for contributors
- `VENDOR.md` — OCCT build/version notes

## License

MIT
