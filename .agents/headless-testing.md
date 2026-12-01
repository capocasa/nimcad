# Headless testing — getting your own eyes

You cannot trust a camera/render fix you haven't seen render. This
environment has no GPU and no root, but full software rendering IS
achievable. Proven recipe (Arch, x86_64):

## 1. Software Vulkan without root

No lavapipe installed and `pacman` needs root. Extract the package to /tmp:

    curl -sL "https://geo.mirror.pkgbuild.com/extra/os/x86_64/mesa-1:26.3.1-3-x86_64.pkg.tar.zst" -o /tmp/mesa.pkg.zst
    curl -sL "https://geo.mirror.pkgbuild.com/extra/os/x86_64/vulkan-swrast-1%3A26.3.1-3-x86_64.pkg.tar.zst" -o /tmp/swrast.pkg.zst
    mkdir -p /tmp/mesa-sw
    tar --zstd -xf /tmp/mesa.pkg.zst    -C /tmp/mesa-sw
    tar --zstd -xf /tmp/swrast.pkg.zst  -C /tmp/mesa-sw

`VK_DRIVER_FILES` needs a JSON manifest, not the .so:

    # /tmp/lvp.json
    {"file_format_version":"1.0.0","ICD":{"library_path":"/tmp/mesa-sw/usr/lib/libvulkan_lvp.so","api_version":"1.3.0"}}

(The system `/usr/lib/libvulkan_intel_hasvk.so` exists but fails
`vkEnumeratePhysicalDevices` with -3 — no DRM. lvp works.)

## 2. Run the viewer headless

    Xvfb :99 -screen 0 1280x2160x24 &
    DISPLAY=:99 openbox &                 # a WM: real ConfigureNotify flow
    DISPLAY=:99 env LD_LIBRARY_PATH=/tmp/mesa-sw/usr/lib \
      VK_DRIVER_FILES=/tmp/lvp.json ./tools/nimcad_view_bin model.nim

Screenshot with `DISPLAY=:99 import -window root out.png` and LOOK at it
(images can be attached into the conversation).

- Without a WM, the X window never resizes after creation — add a WM to
  test resize paths.
- Drive resizes with `xdotool search --name "nimcad" | head -1` +
  `xdotool windowsize $WID <w> <h>`; confirm with `xwininfo -id $WID`.
- Software rendering of big windows is slow (~seconds per 100 frames);
  give sleeps generously and don't trust frame-count timing.

## 3. Test meshes without OCCT

The viewer auto-rebuilds model scripts WITHOUT OCCT link flags, so scripts
using OCCT procs fail there. For viewer tests, write the mesh cache
directly (`$NIMCAD_CACHE` or `~/.cache/nimcad/preview.tri`): magic
`NIMCADTRI1`, uint32 tri count, 9 floats per tri, then minV/maxV (3+3
floats). A 12-triangle box is enough. Both startup paths matter:
cache-present-at-launch and cache-arrives-later (empty at launch).

## 4. Debugging discipline

- Echo state sparingly but precisely (`extent=WxH` on change, not every
  frame at 10 fps software speed).
- Reproduce the USER's geometry (their WM sizes the window after creation;
  recreate that, don't test only the creation size).
- When behavior contradicts your analysis, believe the screenshot. The
  stretch bug "worked" on paper through two fixes until screenshotted.
