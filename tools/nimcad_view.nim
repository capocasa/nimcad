## nimcad live viewer (Vulkan): watches a model's mesh cache and renders it
## in a windy window with a Vulkan swapchain. Focal-point orbit camera:
## left-drag or arrow keys orbit, wheel or Ctrl+arrow zooms. On model change
## the new mesh is swapped in while the camera stays put.
## Usage: nim cpp -r tools/nimcad_view.nim [model.nim]   (Linux/X11 only)

import std/[os, osproc, times, math]
import windy, vmath
import vkrender
import ../src/nimcad/[preview]
import ../src/nimcad/render as nrender

const orbitSpeed = 1.6   # radians/sec with arrow keys
const zoomSpeed = 1.5    # log-units/sec with Ctrl+arrow
const spinSpeed = 1.2    # radians/sec continuous spin (Alt+arrow)

proc fileAge2(path: string): Time =
  if fileExists(path): getLastModificationTime(path) else: Time()

proc mat4mul(a, b: Mat4): Mat4 {.inline.} =
  for i in 0 ..< 4:
    for j in 0 ..< 4:
      var acc = 0.0'f32
      for k in 0 ..< 4:
        acc += a[i, k] * b[k, j]
      result[i, j] = acc

proc perspectiveVulkan(fovyDeg, aspect, near, far: float32): Mat4 =
  ## Vulkan projection: clip z in [0,1], y points down in NDC.
  let f = 1.0 / tan(fovyDeg * PI / 360.0)
  result = Mat4()
  result[0, 0] = f / aspect
  result[1, 1] = -f
  result[2, 2] = far / (near - far)
  result[2, 3] = far * near / (near - far)
  result[3, 2] = -1.0
  result[3, 3] = 0.0

proc lookAtZUp(eye, focal, up: vmath.Vec3): Mat4 =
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

type Camera = object
  focal: vmath.Vec3
  yaw: float32      # radians around +Z
  pitch: float32    # radians above XY plane
  dist: float32
  radius: float32   # bounding sphere radius of current mesh
  half: vmath.Vec3  # half-extents of the mesh bounding box
  center: vmath.Vec3 # bounding-box center (focal drifts from it when framing)

proc eye(c: Camera): vmath.Vec3 =
  vec3(
    c.focal.x + c.dist * cos(c.pitch) * cos(c.yaw),
    c.focal.y + c.dist * cos(c.pitch) * sin(c.yaw),
    c.focal.z + c.dist * sin(c.pitch))

proc viewProj(c: Camera, aspect: float32): Mat4 =
  let near = max(c.dist * 0.02'f32, c.radius * 0.01'f32)
  let far = c.dist * 10.0'f32 + c.radius * 10.0'f32
  let view = lookAtZUp(c.eye, c.focal,
    vec3(0.0, 0.0, if cos(c.pitch) >= 0.0'f32: 1.0'f32 else: -1.0'f32))
  let proj = perspectiveVulkan(50.0'f32, aspect, near, far)
  mat4mul(proj, view)

proc basis(c: Camera): tuple[f, r, u: vmath.Vec3] =
  ## View basis: f points from eye toward the focal point.
  let up = vec3(0.0, 0.0, if cos(c.pitch) >= 0.0'f32: 1.0'f32 else: -1.0'f32)
  result.f = -vec3(
    cos(c.pitch) * cos(c.yaw),
    cos(c.pitch) * sin(c.yaw),
    sin(c.pitch))
  result.r = cross(result.f, up).normalize
  result.u = cross(result.r, result.f)

proc recenter(c: var Camera, aspect, d: float32) =
  ## Shift the focal point so the projected silhouette is centered at
  ## camera distance d. Perspective makes screen position x/depth, so the
  ## needed shift is depth-dependent and must be re-solved when d changes.
  let b = c.basis()
  let tanY = tan(25.0'f32 * PI / 180.0'f32)
  let tanX = tanY * aspect
  var offs: array[8, vmath.Vec3]
  var i = 0
  for sx in [-1.0'f32, 1.0'f32]:
    for sy in [-1.0'f32, 1.0'f32]:
      for sz in [-1.0'f32, 1.0'f32]:
        offs[i] = vec3(sx * c.half.x, sy * c.half.y, sz * c.half.z)
        inc i
  var dx, dy: float32
  for _ in 0 ..< 6:
    var xr: array[8, float32]
    var yr: array[8, float32]
    var zr: array[8, float32]
    for j, off in offs:
      xr[j] = dot(off, b.r) - dx
      yr[j] = dot(off, b.u) - dy
      zr[j] = dot(off, b.f)
    var ixmin, ixmax, iymin, iymax = 0
    for j in 1 ..< 8:
      let nx = xr[j] / ((zr[j] + d) * tanX)
      let ny = yr[j] / ((zr[j] + d) * tanY)
      if nx < xr[ixmin] / ((zr[ixmin] + d) * tanX): ixmin = j
      if nx > xr[ixmax] / ((zr[ixmax] + d) * tanX): ixmax = j
      if ny < yr[iymin] / ((zr[iymin] + d) * tanY): iymin = j
      if ny > yr[iymax] / ((zr[iymax] + d) * tanY): iymax = j
    let zx = zr[ixmin] + zr[ixmax] + 2.0'f32 * d
    dx += (xr[ixmin] * (zr[ixmax] + d) + xr[ixmax] * (zr[ixmin] + d)) / zx
    let zy = zr[iymin] + zr[iymax] + 2.0'f32 * d
    dy += (yr[iymin] * (zr[iymax] + d) + yr[iymax] * (zr[iymin] + d)) / zy
  c.focal = c.center + b.r * dx + b.u * dy

proc fitView(c: var Camera, aspect: float32) =
  ## Fit the bounding box to the viewport for the current view direction:
  ## solve for the smallest camera distance that keeps all 8 box corners
  ## inside the frustum, then shift the focal point so the projected
  ## silhouette is exactly centered. O(8) per pass regardless of mesh
  ## complexity; converges because shifting along r/u never changes a
  ## corner's depth along f.
  let b = c.basis()
  let tanY = tan(25.0'f32 * PI / 180.0'f32)  # fov is 50 deg vertical
  let tanX = tanY * aspect
  var offs: array[8, vmath.Vec3]
  var i = 0
  for sx in [-1.0'f32, 1.0'f32]:
    for sy in [-1.0'f32, 1.0'f32]:
      for sz in [-1.0'f32, 1.0'f32]:
        offs[i] = vec3(sx * c.half.x, sy * c.half.y, sz * c.half.z)
        inc i
  var dx, dy: float32   # accumulated focal shift along r and u
  var d = max(c.dist, c.radius)
  for _ in 0 ..< 6:
    var
      need: float32
      xr: array[8, float32]
      yr: array[8, float32]
      zr: array[8, float32]
    for j, off in offs:
      xr[j] = dot(off, b.r) - dx
      yr[j] = dot(off, b.u) - dy
      zr[j] = dot(off, b.f)
      need = max(need, max(abs(xr[j]) / tanX, abs(yr[j]) / tanY) - zr[j])
    d = max(need, c.radius * 0.5'f32) * 1.04'f32
    # Shift that zeroes the NDC midpoint. Screen position is x/depth, so
    # the NDC extremes are not the linear-x extremes; use the corners
    # extreme in NDC and weight by their depths.
    var ixmin, ixmax, iymin, iymax = 0
    for j in 1 ..< 8:
      let nx = xr[j] / ((zr[j] + d) * tanX)
      let ny = yr[j] / ((zr[j] + d) * tanY)
      if nx < xr[ixmin] / ((zr[ixmin] + d) * tanX): ixmin = j
      if nx > xr[ixmax] / ((zr[ixmax] + d) * tanX): ixmax = j
      if ny < yr[iymin] / ((zr[iymin] + d) * tanY): iymin = j
      if ny > yr[iymax] / ((zr[iymax] + d) * tanY): iymax = j
    let zx = zr[ixmin] + zr[ixmax] + 2.0'f32 * d
    dx += (xr[ixmin] * (zr[ixmax] + d) + xr[ixmax] * (zr[ixmin] + d)) / zx
    let zy = zr[iymin] + zr[iymax] + 2.0'f32 * d
    dy += (yr[iymin] * (zr[iymax] + d) + yr[iymax] * (zr[iymin] + d)) / zy
  c.focal = c.center + b.r * dx + b.u * dy
  c.dist = d

proc placeFor(c: var Camera, mesh: nrender.TriMesh) =
  ## Point the camera at the mesh's bounding-box center, framed to fit.
  let lo = vec3(mesh.minV.x.float32, mesh.minV.y.float32, mesh.minV.z.float32)
  let hi = vec3(mesh.maxV.x.float32, mesh.maxV.y.float32, mesh.maxV.z.float32)
  c.center = (lo + hi) * 0.5'f32
  c.focal = c.center
  c.radius = max(max(hi.x - lo.x, hi.y - lo.y), hi.z - lo.z) * 0.5'f32
  if c.radius <= 0: c.radius = 1.0
  c.half = (hi - lo) * 0.5'f32
  c.yaw = 0.7854'f32   # isometric, same as the Key1 view
  c.pitch = 0.6155'f32
  c.dist = 3.0'f32 * c.radius
  c.fitView(1280.0'f32 / 800.0'f32)

proc wrapPitch(p: var float32) =
  ## Keep pitch in [-pi, pi] so orbiting continues past the poles instead
  ## of stopping at a clamp.
  let twoPi = 2.0'f32 * PI
  if p > PI: p -= twoPi * floor((p + PI) / twoPi)
  if p < -PI: p += twoPi * floor((PI - p) / twoPi)

proc main =
  let modelPath =
    if paramCount() > 0: paramStr(1)
    else: ""

  let cachePath = previewCachePath()

  var mesh: nrender.TriMesh
  if fileExists(cachePath):
    mesh = loadMesh(cachePath)

  var cam: Camera
  cam.placeFor(mesh) # center of the object at start

  var
    lastMouse: IVec2
    haveMouse = false
    lastModelBuild: Time = Time()
    spinYaw, spinPitch: float32
    lastDist: float32 = -1.0
    wasLeft, wasRight, wasUp, wasDown: bool
    prevKeys: set[Button]
    lastCacheAge: Time = fileAge2(cachePath)
    buildProc: Process = nil
    swapchainGood = true
    lastSize: IVec2

  proc rebuild() =
    ## Recompile + run the model script in the background.
    if modelPath == "" or not fileExists(modelPath): return
    if buildProc != nil and buildProc.running: return
    if buildProc != nil: buildProc.close()
    lastModelBuild = fileAge2(modelPath)
    echo "rebuilding ", modelPath
    buildProc = startProcess("nim", workingDir = getCurrentDir(),
      args = ["cpp", "--mm:arc", "--path:src", "-r", modelPath],
      options = {poStdErrToStdOut, poUsePath, poParentStreams})

  if modelPath != "" and fileAge2(modelPath) != lastModelBuild:
    rebuild()

  let window = newWindow("nimcad — " & modelPath.extractFilename, ivec2(1280, 800))
  # no GL context: this window is driven through Vulkan

  # windy keeps its X window id in the (private) `handle` field; reach it
  # via runtime reflection
  var xid = 0'u64
  for name, field in window[].fieldPairs:
    when name == "handle":
      xid = uint64(uint(field))
  doAssert xid != 0, "could not get X window id from windy"

  var ren = newRenderer(xid)
  if mesh.tris.len > 0:
    ren[].uploadMesh(mesh)

  # Re-fit now that the real window size (and aspect) is known; placeFor
  # had to guess the aspect before the window existed.
  if window.size.y != 0:
    cam.fitView(window.size.x.float32 / window.size.y.float32)

  window.onFrame = proc() =
    # -- input
    let keys = window.buttonDown
    let ctrl = keys[KeyLeftControl] or keys[KeyRightControl]
    let alt = keys[KeyLeftAlt] or keys[KeyRightAlt]
    var dt = 1.0'f32 / 60.0

    if window.buttonDown[MouseLeft]:
      let m = window.mousePos
      if haveMouse:
        cam.yaw += (m.x - lastMouse.x).float * 0.008
        cam.pitch += (m.y - lastMouse.y).float * 0.008
        wrapPitch(cam.pitch)
      lastMouse = m
      haveMouse = true
    else:
      haveMouse = false

    if alt:
      # Alt+arrow toggles continuous rotation in that direction
      # (edge-triggered: fires once per key press)
      if keys[KeyLeft] and not wasLeft:
        spinYaw = if spinYaw < 0: 0.0'f32 else: -spinSpeed
        spinPitch = 0.0
      if keys[KeyRight] and not wasRight:
        spinYaw = if spinYaw > 0: 0.0'f32 else: spinSpeed
        spinPitch = 0.0
      if keys[KeyUp] and not wasUp:
        spinPitch = if spinPitch > 0: 0.0'f32 else: spinSpeed
        spinYaw = 0.0
      if keys[KeyDown] and not wasDown:
        spinPitch = if spinPitch < 0: 0.0'f32 else: -spinSpeed
        spinYaw = 0.0
    elif not ctrl:
      if keys[KeyLeft]:  cam.yaw -= orbitSpeed * dt
      if keys[KeyRight]: cam.yaw += orbitSpeed * dt
      if keys[KeyUp]:    cam.pitch += orbitSpeed * dt
      if keys[KeyDown]:  cam.pitch -= orbitSpeed * dt
    if not ctrl:
      cam.yaw += spinYaw * dt
      cam.pitch += spinPitch * dt
      wrapPitch(cam.pitch)

    let sd = window.scrollDelta
    if sd.y != 0:
      # windy/X11 delivers +-10 per wheel notch; normalize to +-1
      cam.dist *= pow(0.85'f32, -sd.y * 0.1'f32)
    if ctrl:
      if keys[KeyUp] or keys[KeyRight]:
        cam.dist /= pow(zoomSpeed, dt)
      if keys[KeyDown] or keys[KeyLeft]:
        cam.dist *= pow(zoomSpeed, dt)
    cam.dist = clamp(cam.dist, cam.radius * 0.2'f32, cam.radius * 200.0'f32)

    # -- view hotkeys (edge-triggered) and +/-(=) zoom (held)
    let downSet = set[Button](keys)
    let pressed = downSet - prevKeys
    if pressed.contains(KeyEqual): cam.dist /= 1.25'f32
    if pressed.contains(KeyMinus): cam.dist *= 1.25'f32
    let winAspect =
      if window.size.y != 0: window.size.x.float32 / window.size.y.float32 else: 1.0'f32
    proc setView(yaw, pitch: float32) =
      cam.yaw = yaw
      cam.pitch = pitch
      wrapPitch(cam.pitch)
      cam.recenter(winAspect, cam.dist)   # keep zoom, just re-center
    if pressed.contains(Key1): setView(0.7854'f32, 0.6155'f32)  # isometric
    if pressed.contains(Key2): setView(-PI / 2, 0.0'f32)        # front (-Y)
    if pressed.contains(Key3): setView(PI / 2, 0.0'f32)         # rear (+Y)
    if pressed.contains(Key4): setView(cam.yaw, PI / 2)         # top (+Z)
    if pressed.contains(Key5): setView(cam.yaw, -PI / 2)        # bottom (-Z)
    if pressed.contains(Key6): setView(PI, 0.0'f32)             # left (-X)
    if pressed.contains(Key7): setView(0.0'f32, 0.0'f32)        # right (+X)
    if pressed.contains(Key0):
      cam.fitView(winAspect)
    cam.dist = clamp(cam.dist, cam.radius * 0.2'f32, cam.radius * 200.0'f32)

    # -- model rebuild finished?
    if buildProc != nil and not buildProc.running:
      buildProc.close()
      buildProc = nil

    let modelAge = if modelPath != "": modelPath.fileAge2 else: Time()
    if modelPath != "" and modelAge != lastModelBuild and
        (buildProc == nil or not buildProc.running):
      rebuild()

    # -- background reload: swap mesh in, keep camera
    let cacheAge = cachePath.fileAge2
    if cacheAge != lastCacheAge and fileExists(cachePath):
      try:
        let fresh = loadMesh(cachePath)
        ren[].uploadMesh(fresh) # camera untouched: swap looks instant
        mesh = fresh
        let lo = vec3(fresh.minV.x.float32, fresh.minV.y.float32, fresh.minV.z.float32)
        let hi = vec3(fresh.maxV.x.float32, fresh.maxV.y.float32, fresh.maxV.z.float32)
        cam.radius = max(max(hi.x - lo.x, hi.y - lo.y), hi.z - lo.z) * 0.5'f32
        cam.half = (hi - lo) * 0.5'f32
        cam.center = (lo + hi) * 0.5'f32
        cam.dist = clamp(cam.dist, cam.radius * 0.2'f32, cam.radius * 200.0'f32)
        echo "reloaded mesh (", fresh.tris.len, " tris)"
      except CatchableError as e:
        echo "reload failed, keeping old mesh: ", e.msg
      lastCacheAge = cacheAge

    wasLeft = keys[KeyLeft]
    wasRight = keys[KeyRight]
    wasUp = keys[KeyUp]
    wasDown = keys[KeyDown]
    prevKeys = downSet

    # Zooming changed the depth-dependent perspective centering; re-solve it
    if cam.dist != lastDist:
      cam.recenter(winAspect, cam.dist)
      lastDist = cam.dist

    # -- render
    let size = window.size
    if size != lastSize:
      lastSize = size
      swapchainGood = true
    if ren[].frame mod 60 == 59:
      swapchainGood = true # retry swapchain after out-of-date frames
    if swapchainGood and size.x > 0 and size.y > 0:
      if ren[].extent.width != size.x.uint32 or
          ren[].extent.height != size.y.uint32:
        ren[].recreateSwapchain()
      swapchainGood = false

    var aspect = if size.y != 0: size.x.float / size.y.float else: 1.0
    var mvp = cam.viewProj(aspect.float32)

    var model = mat4()
    ren[].drawFrame(mvp, model)

  while not window.closeRequested:
    pollEvents()

  ren[].destroyRenderer()

main()
