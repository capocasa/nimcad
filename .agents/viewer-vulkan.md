# Viewer window/render loop (`tools/vkrender.nim`, `tools/nimcad_view.nim`)

X11 + Vulkan via windy. The frame handler is the whole app: input → camera
→ mesh reload → swapchain sync → render.

## The ground-truth rule: window.size lies

X can resize the window (WM, xdotool, tiling) without windy's
`window.size` ever updating. Anything derived from `window.size` after
startup is suspect. `caps.currentExtent` (via
`vkGetPhysicalDeviceSurfaceCapabilitiesKHR`) is the ground truth:

- `vkrender.checkSwapchainSize()` queries it every frame and recreates the
  swapchain when it differs. Recreate compares extent against the surface,
  never against `window.size`.
- The camera aspect and resize re-centering derive from `ren[].extent`,
  not `window.size`.

If the render appears STRETCHED after a resize, the swapchain extent didn't
follow the window — check this path first.

## Camera and resize

- Resizes never mutate camera parameters (`handleResize` only re-centers;
  the centering shift depends on aspect). Angular size is preserved;
  resize-back restores the original exactly. See `.agents/viewer-camera.md`.
- Verify resize behavior visually, not logically — the stretch bug passed
  code review twice and was only caught in a screenshot.

## Mesh lifecycle

- Startup: load cache if present → `setBox` + fit. The cache may NOT exist
  at first launch (the model builds in the background): a `haveCam` flag
  makes the FIRST mesh to arrive get the full isometric fit; only later
  swaps keep the camera. Without this the camera stays zero-initialized
  (focal at the origin, dist 0) — the "points nowhere" bug.
- Later reloads deliberately keep the camera (live-edit UX) but refresh
  `radius`/`half`/`center` so fit and clamps stay valid.

## Vulkan specifics

- Push constants upload with a transpose: `pc.mvp[i] = mvp[i mod 4, i div 4]`
  (Nim row-major → GLSL column-major). The shader then does `mvp * v`
  correctly. Remember this when writing tests or new matrix code.
- Command buffers are re-recorded each frame with the current extent for
  viewport/scissor — keep it that way; recording once is a resize bug.
- Handle `VK_ERROR_OUT_OF_DATE`/suboptimal from acquire by flagging a
  recreate for the next frames (`swapchainGood` retry every 60 frames).
