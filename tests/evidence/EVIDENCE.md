# Live viewer verification evidence (Linux/X11, Xvfb + lavapipe Vulkan ICD)

Run: `tools/nimcad_view` (windy window, Vulkan swapchain), demo model
`examples/live_demo.nim` (box 80x60x40), then controlled input via xdotool,
screenshots via xwd. Images: step0..step3.png in this directory.

Viewer log during run:
    reloaded mesh (12 tris)          <- cache file changed; swapped without camera reset

Screenshot comparisons (non-background pixels, bounding box, distinct face
shades — a shaded box shows one shade per visible face):

  start:                          320974 px  bbox x[216,1000] y[120,799]   3 shades
  after-orbit (Right 1.2s):       341338 px  bbox x[214,1006] y[153,719]   2 shades
  after-zoom-in (3 wheel clicks): 908239 px  bbox x[0,1279]   y[24,799]    3 shades
  after-mesh-swap (140x30x15):    412229 px  bbox x[0,1279]   y[391,799]   2 shades

Interpretation:
- orbit: silhouette shifts right/up, different faces visible -> arrow-key
  orbit around the focal point works.
- zoom: object grows to fill the window -> wheel zoom works.
- mesh swap: geometry changes to the new wide flat box while the view
  direction/zoom stay put (no camera reset) -> watch + instant swap works.
- Ctrl+Up/Down zoom verified the same way in an earlier pass (object grows
  while Ctrl+Up held).
- Frames presented throughout: every screenshot shows the swapchain clear
  color (23,26,31) plus shaded geometry, i.e. vkQueuePresentKHR output.
