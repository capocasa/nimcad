# Live viewer (tools/nimcad_view.nim)

Windy (X11) window + Vulkan renderer (tools/vkrender.nim) showing the model
mesh cache live.

Usage (Linux/X11):
  nim cpp --mm:arc --path:src --path:<path-to-vk14> -r tools/nimcad_view.nim [model.nim]

- Model script calls `writePreview()` on a Shape; the viewer watches the
  cache file (NIMCAD_CACHE or ~/.cache/nimcad/preview.tri) and swaps the
  mesh in without moving the camera.
- Windy keeps its X window id in a private field; the viewer reads it via
  fieldPairs reflection and creates a VK_KHR_xlib_surface on it.
- MVP is passed via push constants (128 bytes, vertex stage).
- Shaders: tools/shaders/*.vert/frag, compiled to .spv with glslc and
  loaded at runtime. Recompile after editing:
    glslc tools/shaders/tri.vert -o tools/shaders/tri.vert.spv
- Controls: left-drag or arrows orbit around the focal point (the mesh
  bounding-box center, computed once at first load; pitch is unclamped
  and wraps, so you can rotate through the poles); Alt+arrow toggles
  continuous rotation in that direction (press again to stop); wheel or
  Ctrl+arrow keys zoom; `-`/`=` step zoom in/out; `1` isometric, `2`-`7`
  front/rear/top/bottom/left/right views, `0` fit to screen; no other UI
  by design.
- Debug: build with -d:vkDebug to enable VK_LAYER_KHRONOS_validation.
