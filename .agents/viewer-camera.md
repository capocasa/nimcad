# Viewer camera math (`tools/viewcam.nim`)

The camera is a focal-point orbit camera: `yaw`/`pitch`/`dist` around
`focal`, with a 50° vertical fov. All fit/centering math lives in
`tools/viewcam.nim`, unit-tested by `tests/viewcam_test.nim` — no window
needed. Keep it that way: every camera bugfix should come with a test there.

## The model that works

- **Fit (`fitView`)**: project the bounding box's 8 corners into the current
  view basis and solve for the smallest distance keeping them inside the
  frustum. Horizontal limit is `tan(fov/2)*aspect`, vertical is `tan(fov/2)` —
  do not swap them (that was the "cutoff left/right on tall windows" bug).
  O(8) per pass; mesh complexity is irrelevant. Never use per-triangle
  geometry for framing; the bbox is the proven, fast, universal proxy.
- **Centering (`recenter`/`solveShift`)**: perspective makes screen position
  `x/depth`, so the centering shift is depth-dependent and must be re-solved
  whenever `dist` OR `aspect` changes. The NDC midpoint is monotone in the
  shift — solve by bisection. A one-shot closed form or fixed-point iteration
  oscillates when the NDC-extreme corners swap under strong perspective.
- **Absolute, never incremental**: `recenter` and `fitView` set
  `focal = center + shift` from the tracked `center` field. Applying shifts
  incrementally onto an already-shifted focal accumulates drift (the
  "random angles/centering" bug). This is the single most important lesson:
  **stateless recomputation beats incremental updates**.
- **Zoom-to-fit as the intuitive parameterization**: the camera is the
  parameter set; a resize must not mutate it. The fit is recomputed from
  parameters, so resize-back restores the original image exactly with no
  stored state.
- **View hotkeys (1–7) change only the angle**; keep the user's zoom by
  re-centering at the current distance. Key `0` is the explicit re-fit.
- Startup default: isometric (`yaw=0.7854`, `pitch=0.6155`) + fit, via
  `setBox` on the first mesh (see viewer-vulkan for the first-arrival path).

## Test conventions

- Project through the REAL matrices in tests. vmath's `Mat4 * Vec4` applies
  the TRANSPOSE of the stored matrix (it multiplies by stored rows as
  columns). The viewer's shader receives the matrix transposed for GLSL
  column-major (`vkrender.nim` push-constant upload), so tests must do an
  explicit row-major clip: `clip[i] = Σ_j m[i,j] * p[j]`. Using vmath `*`
  silently tests the transposed projection — which produced phantom
  "failures" that were actually test bugs.
- Cover: fit tightness + centering across shapes × views × aspects,
  startup default, recenter idempotence, zoom stability, hotkeys keeping
  zoom, extreme shapes, resize round-trip.
