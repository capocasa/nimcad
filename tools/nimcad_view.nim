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

import viewcam

proc fileAge2(path: string): Time =
  if fileExists(path): getLastModificationTime(path) else: Time()

proc main =
  let modelPath =
    if paramCount() > 0: paramStr(1)
    else: ""

  let cachePath = previewCachePath()

  var mesh: nrender.TriMesh
  if fileExists(cachePath):
    mesh = loadMesh(cachePath)

  var cam: Camera
  var haveCam = false   # true once any mesh has been framed
  if mesh.tris.len > 0:
    let lo = vec3(mesh.minV.x.float32, mesh.minV.y.float32, mesh.minV.z.float32)
    let hi = vec3(mesh.maxV.x.float32, mesh.maxV.y.float32, mesh.maxV.z.float32)
    cam.setBox(lo, hi) # isometric fit at start
    haveCam = true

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

  # Fit once the real window size is known; setBox had to guess the
  # aspect before the window existed. Later resizes are handled per-frame
  # by scaling the distance for the new aspect.
  if ren[].extent.height != 0:
    cam.fitView(ren[].extent.width.float32 / ren[].extent.height.float32)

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
      if ren[].extent.height != 0:
        ren[].extent.width.float32 / ren[].extent.height.float32
      else: 1.0'f32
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
        ren[].uploadMesh(fresh)
        mesh = fresh
        let lo = vec3(fresh.minV.x.float32, fresh.minV.y.float32, fresh.minV.z.float32)
        let hi = vec3(fresh.maxV.x.float32, fresh.maxV.y.float32, fresh.maxV.z.float32)
        if not haveCam:
          # First mesh to arrive (cache was empty at startup): frame it.
          cam.setBox(lo, hi)
          cam.fitView(ren[].extent.width.float32 / ren[].extent.height.float32)
          haveCam = true
        else:
          # Later swaps keep the camera; just track the new bounds so fit
          # and clamps stay valid.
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
    # The X server may resize the window without windy's window.size ever
    # updating; the surface capabilities are the ground truth. Recenter on
    # aspect change: the camera itself never moves on resize, so the image
    # keeps its angular size and resizing back restores it exactly.
    if ren[].checkSwapchainSize():
      let a = ren[].extent.width.float32 / ren[].extent.height.float32
      cam.handleResize(a)
      lastDist = cam.dist
    if ren[].frame mod 60 == 59:
      swapchainGood = true # retry swapchain after out-of-date frames
    if swapchainGood:
      swapchainGood = false

    var aspect = ren[].extent.width.float / ren[].extent.height.float
    var mvp = cam.viewProj(aspect.float32)

    var model = mat4()
    ren[].drawFrame(mvp, model)

  while not window.closeRequested:
    pollEvents()

  ren[].destroyRenderer()

main()
