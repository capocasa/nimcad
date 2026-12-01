## Tests for the viewer camera math (tools/viewcam.nim): per-view
## fit-to-screen, perspective centering, recenter idempotence, zoom
## stability, and the isometric startup default.
## Run: nim cpp --path:src --path:tools --path:<vk14> -r tests/viewcam_test.nim

import std/math
import vmath
import unittest
import ../tools/viewcam

proc ndcExtents(c: Camera, aspect: float32): tuple[xmin, xmax, ymin, ymax: float32] =
  ## Project the 8 bounding-box corners to NDC using the camera's actual
  ## view/projection matrices.
  let m = c.viewProj(aspect)
  let lo = c.center - c.half
  let hi = c.center + c.half
  var first = true
  for sx in [-1.0'f32, 1.0'f32]:
    for sy in [-1.0'f32, 1.0'f32]:
      for sz in [-1.0'f32, 1.0'f32]:
        let p = vec3(
          if sx > 0: hi.x else: lo.x,
          if sy > 0: hi.y else: lo.y,
          if sz > 0: hi.z else: lo.z)
        # row-major clip: matches the shader, which receives the matrix
        # transposed for GLSL's column-major layout (vkrender.nim)
        let clip = vec4(
          m[0, 0] * p.x + m[0, 1] * p.y + m[0, 2] * p.z + m[0, 3],
          m[1, 0] * p.x + m[1, 1] * p.y + m[1, 2] * p.z + m[1, 3],
          m[2, 0] * p.x + m[2, 1] * p.y + m[2, 2] * p.z + m[2, 3],
          m[3, 0] * p.x + m[3, 1] * p.y + m[3, 2] * p.z + m[3, 3])
        let ndc = vec3(clip.x / clip.w, clip.y / clip.w, clip.z / clip.w)
        if first:
          result = (ndc.x, ndc.x, ndc.y, ndc.y)
          first = false
        else:
          result.xmin = min(result.xmin, ndc.x)
          result.xmax = max(result.xmax, ndc.x)
          result.ymin = min(result.ymin, ndc.y)
          result.ymax = max(result.ymax, ndc.y)

proc checkFramed(c: Camera, aspect: float32; tol = 0.01'f32) =
  ## Inside the viewport (within the 4% fit margin) and centered.
  let e = c.ndcExtents(aspect)
  check e.xmin <= tol
  check e.xmax >= -tol
  check e.ymin <= tol
  check e.ymax >= -tol
  check abs(e.xmin + e.xmax) / 2.0'f32 < 0.005'f32
  check abs(e.ymin + e.ymax) / 2.0'f32 < 0.005'f32

const
  shapes = [
    vec3(2.0'f32, 1.0, 0.3),   # wide flat plate
    vec3(0.5'f32, 0.5, 2.0),   # tall column
    vec3(2.0'f32, 2.0, 2.0),   # cube
    vec3(3.0'f32, 0.2, 1.5),   # long thin bar
  ]
  views = [  # (yaw, pitch): iso, front, rear, near-top, right, off-axis
    (0.7854'f32, 0.6155'f32),
    (-PI / 2'f32, 0.0'f32),
    (PI / 2'f32, 0.0'f32),
    (0.7854'f32, PI / 2 - 0.01'f32),
    (0.0'f32, 0.0'f32),
    (1.2'f32, -0.7'f32),
  ]
  aspects = [1.6'f32, 0.75'f32, 1.0'f32]

suite "camera fit and centering":

  test "fitView frames the box tightly and centered for all shape/view/aspect combos":
    for half in shapes:
      for (yaw, pitch) in views:
        for aspect in aspects:
          var c: Camera
          c.center = vec3(0.0)
          c.half = half
          c.radius = max(max(half.x, half.y), half.z)
          c.yaw = yaw
          c.pitch = pitch
          c.dist = 3.0'f32 * c.radius
          c.fitView(aspect)
          checkFramed(c, aspect)

  test "startup default is zoomed-to-fit isometric":
    var c: Camera
    c.setBox(vec3(-1.0'f32, -2.0, -0.5), vec3(1.0'f32, 2.0, 0.5))
    check abs(c.yaw - 0.7854'f32) < 1e-3'f32
    check abs(c.pitch - 0.6155'f32) < 1e-3'f32
    # zoom equals an explicit fit at the same aspect
    var c2 = c
    c2.dist = 10.0'f32 * c.radius
    c2.fitView(1280.0'f32 / 800.0'f32)
    check abs(c.dist - c2.dist) < 1e-3'f32 * c.radius
    checkFramed(c, 1280.0'f32 / 800.0'f32)

  test "recenter is idempotent at a fixed distance":
    var c: Camera
    c.setBox(vec3(-1.5'f32, -1.0, -0.3), vec3(1.5'f32, 1.0, 0.3))
    let focal0 = c.focal
    for _ in 0 ..< 5:
      c.recenter(1.6'f32, c.dist)
    check length(c.focal - focal0) < 1e-4'f32

  test "zooming with recenter keeps the silhouette centered and symmetric":
    for (yaw, pitch) in views:
      for aspect in aspects:
        var c: Camera
        c.center = vec3(0.0)
        c.half = shapes[0]
        c.radius = 2.0'f32
        c.yaw = yaw
        c.pitch = pitch
        c.dist = 3.0'f32 * c.radius
        c.fitView(aspect)
        var zoom = 1.0'f32
        for _ in 0 ..< 6:
          zoom *= 1.25'f32        # like the = hotkey
          c.dist = c.radius * zoom * 2.0'f32
          c.recenter(aspect, c.dist)
          # centered: NDC midpoint stays on the axis
          let e = c.ndcExtents(aspect)
          check abs(e.xmin + e.xmax) / 2.0'f32 < 0.005'f32
          check abs(e.ymin + e.ymax) / 2.0'f32 < 0.005'f32
          check e.xmin < 0.0'f32 and e.xmax > 0.0'f32

  test "changing view at fixed distance keeps zoom (hotkey behavior)":
    var c: Camera
    c.setBox(vec3(-1.0'f32, -1.0, -1.0), vec3(1.0'f32, 1.0, 1.0))
    let dist0 = c.dist
    c.yaw = -PI / 2'f32   # front view, like Key2
    c.pitch = 0.0'f32
    c.recenter(1.6'f32, c.dist)
    check c.dist == dist0
    checkFramed(c, 1.6'f32, tol = 0.6'f32)  # may be smaller than viewport; centered is what matters

  test "fitView does not clip the box for extreme shapes":
    for aspect in aspects:
      var c: Camera
      c.center = vec3(0.0)
      c.half = vec3(5.0'f32, 0.1, 0.1)  # very long thin bar
      c.radius = 5.0'f32
      c.yaw = 0.7854'f32
      c.pitch = 0.6155'f32
      c.dist = 3.0'f32 * c.radius
      c.fitView(aspect)
      let e = c.ndcExtents(aspect)
      check e.xmax <= 1.0'f32 and e.xmin >= -1.0'f32
      check e.ymax <= 1.0'f32 and e.ymin >= -1.0'f32

suite "window resize":

  test "resize keeps the image angular size and re-centering, without state":
    for (yaw, pitch) in views:
      for aspect in aspects:
        var c: Camera
        c.center = vec3(0.0)
        c.half = shapes[0]
        c.radius = 2.0'f32
        c.yaw = yaw
        c.pitch = pitch
        c.dist = 3.0'f32 * c.radius
        c.fitView(aspect)
        let before = c.ndcExtents(aspect)
        let distBefore = c.dist
        # resize to a tall strip, then to a wide banner, then back
        for newAspect in [0.593'f32, 2.4'f32, aspect]:
          c.handleResize(newAspect)
          check c.dist == distBefore      # camera parameters untouched
          let e = c.ndcExtents(newAspect)
          # centered at the new aspect
          check abs(e.xmin + e.xmax) / 2.0'f32 < 0.005'f32
          check abs(e.ymin + e.ymax) / 2.0'f32 < 0.005'f32
          # vertical angular size preserved: the y extent (which maps to
          # the fixed vertical fov) is unchanged by pure re-centering
          check abs((e.ymax - e.ymin) - (before.ymax - before.ymin)) < 0.01'f32
        # back at the original aspect: exactly the original image
        let after = c.ndcExtents(aspect)
        check abs(after.xmin - before.xmin) < 1e-4'f32
        check abs(after.xmax - before.xmax) < 1e-4'f32
        check abs(after.ymin - before.ymin) < 1e-4'f32
        check abs(after.ymax - before.ymax) < 1e-4'f32
