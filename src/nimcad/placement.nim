## Placement arithmetic: frames, translation and rotation as first-class
## values, applied with `*`. Mirrors build123d's placement algebra.

import std/math
import core

type
  Frame* = object
    ## Rigid transform: translation + rotation quaternion. Composable.
    px*, py*, pz*: float
    qx*, qy*, qz*, qw*: float

proc frameIdentity*(): Frame {.used.} =
  api("frameIdentity")
  Frame(qw: 1.0)

proc pos*(x, y, z: float): Frame =
  api("pos")
  Frame(px: x, py: y, pz: z, qw: 1.0)

proc rotZ*(degrees: float): Frame =
  api("rotZ")
  let r = degrees.degToRad
  Frame(qz: sin(r / 2), qw: cos(r / 2))

proc rotX*(degrees: float): Frame =
  api("rotX")
  let r = degrees.degToRad
  Frame(qx: sin(r / 2), qw: cos(r / 2))

proc rotY*(degrees: float): Frame =
  api("rotY")
  let r = degrees.degToRad
  Frame(qy: sin(r / 2), qw: cos(r / 2))

proc `*`*(a, b: Frame): Frame =
  ## Compose transforms: `a * b` applies b first, then a.
  api("frame compose *")
  stub("frame compose *")

proc `*`*(f: Frame, s: Shape): Shape =
  ## Place a shape.
  api("place shape *")
  stub("place shape *")

proc mirrorYZ*(): Frame =
  ## Degenerate frame used by `mirror` (scale -1 handled specially in wiring).
  api("mirrorYZ")
  stub("mirrorYZ")
