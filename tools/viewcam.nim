## Focal-point orbit camera for the live viewer: frustum fitting and
## perspective centering of the mesh bounding box, kept in its own module
## so the math is unit-testable without a window.

import std/math
import vmath

const fovY = 50.0'f32  # vertical field of view in degrees

proc mat4mul*(a, b: Mat4): Mat4 {.inline.} =
  for i in 0 ..< 4:
    for j in 0 ..< 4:
      var acc = 0.0'f32
      for k in 0 ..< 4:
        acc += a[i, k] * b[k, j]
      result[i, j] = acc

proc perspectiveVulkan*(fovyDeg, aspect, near, far: float32): Mat4 =
  ## Vulkan projection: clip z in [0,1], y points down in NDC.
  let f = 1.0 / tan(fovyDeg * PI / 360.0)
  result = Mat4()
  result[0, 0] = f / aspect
  result[1, 1] = -f
  result[2, 2] = far / (near - far)
  result[2, 3] = far * near / (near - far)
  result[3, 2] = -1.0
  result[3, 3] = 0.0

proc lookAtZUp*(eye, focal, up: vmath.Vec3): Mat4 =
  ## Right-handed lookAt producing a view matrix (world -> view).
  ## vmath matrices are row-major: rows are the transform's rows.
  let f = (focal - eye).normalize
  let r = cross(f, up).normalize
  let u = cross(r, f)
  result = Mat4()
  result[0, 0] = r.x;  result[0, 1] = r.y;  result[0, 2] = r.z
  result[1, 0] = u.x;  result[1, 1] = u.y;  result[1, 2] = u.z
  result[2, 0] = -f.x; result[2, 1] = -f.y; result[2, 2] = -f.z
  result[0, 3] = -dot(r, eye)
  result[1, 3] = -dot(u, eye)
  result[2, 3] = dot(f, eye)
  result[3, 3] = 1.0

type Camera* = object
  focal*: vmath.Vec3
  yaw*: float32      # radians around +Z
  pitch*: float32    # radians above XY plane
  dist*: float32
  radius*: float32   # bounding sphere radius of current mesh
  half*: vmath.Vec3  # half-extents of the mesh bounding box
  center*: vmath.Vec3 # bounding-box center (focal drifts from it when framing)

proc eye*(c: Camera): vmath.Vec3 =
  vec3(
    c.focal.x + c.dist * cos(c.pitch) * cos(c.yaw),
    c.focal.y + c.dist * cos(c.pitch) * sin(c.yaw),
    c.focal.z + c.dist * sin(c.pitch))

proc viewProj*(c: Camera, aspect: float32): Mat4 =
  let near = max(c.dist * 0.02'f32, c.radius * 0.01'f32)
  let far = c.dist * 10.0'f32 + c.radius * 10.0'f32
  let view = lookAtZUp(c.eye, c.focal,
    vec3(0.0, 0.0, if cos(c.pitch) >= 0.0'f32: 1.0'f32 else: -1.0'f32))
  let proj = perspectiveVulkan(fovY, aspect, near, far)
  mat4mul(proj, view)

proc basis*(c: Camera): tuple[f, r, u: vmath.Vec3] =
  ## View basis: f points from eye toward the focal point.
  let up = vec3(0.0, 0.0, if cos(c.pitch) >= 0.0'f32: 1.0'f32 else: -1.0'f32)
  result.f = -vec3(
    cos(c.pitch) * cos(c.yaw),
    cos(c.pitch) * sin(c.yaw),
    sin(c.pitch))
  result.r = cross(result.f, up).normalize
  result.u = cross(result.r, result.f)

proc cornerOffsets(c: Camera): array[8, vmath.Vec3] =
  var i = 0
  for sx in [-1.0'f32, 1.0'f32]:
    for sy in [-1.0'f32, 1.0'f32]:
      for sz in [-1.0'f32, 1.0'f32]:
        result[i] = vec3(sx * c.half.x, sy * c.half.y, sz * c.half.z)
        inc i

proc solveShift(offs: array[8, vmath.Vec3]; b: tuple[f, r, u: vmath.Vec3];
    tanX, tanY, d: float32): tuple[dx, dy: float64] =
  ## Lateral focal shift that zeroes the NDC midpoint of the projected box
  ## corners at camera distance d. The NDC midpoint is continuous and
  ## strictly decreasing in the shift, so bisection always converges
  ## (fixed-point iteration can oscillate when the extreme corners swap).
  let span = max(max(offs[0].length, offs[7].length), 1.0'f32).float64
  var xr, yr, zr: array[8, float64]
  for j, off in offs:
    xr[j] = dot(off, b.r).float64
    yr[j] = dot(off, b.u).float64
    zr[j] = dot(off, b.f).float64

  proc midX(s: float64): float64 =
    var lo = 1.0e30
    var hi = -1.0e30
    for j in 0 ..< 8:
      if zr[j] + d.float64 < 1.0e-3: continue  # corner at/behind the eye
      let v = (xr[j] - s) / ((zr[j] + d.float64) * tanX.float64)
      lo = min(lo, v); hi = max(hi, v)
    (lo + hi) * 0.5

  proc midY(s: float64): float64 =
    var lo = 1.0e30
    var hi = -1.0e30
    for j in 0 ..< 8:
      let v = (yr[j] - s) / ((zr[j] + d.float64) * tanY.float64)
      lo = min(lo, v); hi = max(hi, v)
    (lo + hi) * 0.5

  proc bisect(f: proc(s: float64): float64 {.closure.}): float64 =
    var lo = -8.0 * span
    var hi = 8.0 * span
    var flo = f(lo)
    let fhi = f(hi)
    # expand the bracket if needed (midpoint is decreasing in the shift)
    var k = 0
    while flo * fhi > 0 and k < 60:
      lo *= 2.0; hi *= 2.0
      flo = f(lo)
      inc k
    for _ in 0 ..< 80:
      let mid = (lo + hi) * 0.5
      if f(mid) * flo <= 0:
        hi = mid
      else:
        lo = mid
        flo = f(mid)
    (lo + hi) * 0.5

  result.dx = bisect(midX)
  result.dy = bisect(midY)

proc recenter*(c: var Camera, aspect, d: float32) =
  ## Shift the focal point so the projected silhouette is centered at
  ## camera distance d. Perspective makes screen position x/depth, so the
  ## needed shift is depth-dependent and must be re-solved when d changes.
  let b = c.basis()
  let tanY = tan(fovY * 0.5'f32 * PI / 180.0'f32)
  let tanX = tanY * aspect
  let offs = c.cornerOffsets()
  let s = solveShift(offs, b, tanX, tanY, d)
  c.focal = c.center + b.r * s.dx.float32 + b.u * s.dy.float32

proc fitView*(c: var Camera, aspect: float32) =
  ## Fit the bounding box to the viewport for the current view direction:
  ## solve for the smallest camera distance that keeps all 8 box corners
  ## inside the frustum, then shift the focal point so the projected
  ## silhouette is exactly centered. O(8) per pass regardless of mesh
  ## complexity; converges because shifting along r/u never changes a
  ## corner's depth along f.
  let b = c.basis()
  let tanY = tan(fovY * 0.5'f32 * PI / 180.0'f32)  # fov is 50 deg vertical
  let tanX = tanY * aspect
  let offs = c.cornerOffsets()
  var dx, dy: float64
  var d = max(c.dist, c.radius)
  # Alternate: distance that contains the box given the current shift,
  # then the centering shift for that distance. Both converge to a
  # consistent (distance, shift) fixed point.
  for _ in 0 ..< 8:
    var need: float32
    for off in offs:
      let xr = dot(off, b.r) - dx.float32
      let yr = dot(off, b.u) - dy.float32
      let zr = dot(off, b.f)
      need = max(need, max(abs(xr) / tanX, abs(yr) / tanY) - zr)
    d = max(need, c.radius * 0.5'f32) * 1.04'f32
    let s = solveShift(offs, b, tanX, tanY, d)
    dx = s.dx
    dy = s.dy
  c.focal = c.center + b.r * dx.float32 + b.u * dy.float32
  c.dist = d

proc setBox*(c: var Camera, lo, hi: vmath.Vec3) =
  ## Point the camera at the bounding-box center in the default (isometric)
  ## view, framed to fit.
  c.center = (lo + hi) * 0.5'f32
  c.focal = c.center
  c.radius = max(max(hi.x - lo.x, hi.y - lo.y), hi.z - lo.z) * 0.5'f32
  if c.radius <= 0: c.radius = 1.0
  c.half = (hi - lo) * 0.5'f32
  c.yaw = 0.7854'f32   # isometric
  c.pitch = 0.6155'f32
  c.dist = 3.0'f32 * c.radius
  c.fitView(1280.0'f32 / 800.0'f32)

proc wrapPitch*(p: var float32) =
  ## Keep pitch in [-pi, pi] so orbiting continues past the poles instead
  ## of stopping at a clamp.
  let twoPi = 2.0'f32 * PI
  if p > PI: p -= twoPi * floor((p + PI) / twoPi)
  if p < -PI: p += twoPi * floor((PI - p) / twoPi)

proc handleResize*(c: var Camera, newAspect: float32) =
  ## The camera itself never moves on resize: with a fixed vertical fov
  ## the image keeps its angular size (perception-equivalent), the window
  ## just reveals more or less around it. Resizing back restores the
  ## previous image with no stored state. Only the perspective centering
  ## must be re-solved, because it depends on the aspect.
  c.recenter(newAspect, c.dist)
