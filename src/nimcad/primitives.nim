## Named-parameter primitives — the OpenSCAD mental model, algebra style.
## All shapes centered unless the `at` frame is given.

import core

type
  Align* = enum aCenter, aMin, aMax

proc box*(w, d, h: float; alignX: Align = aCenter; alignY: Align = aCenter;
          alignZ: Align = aCenter): Shape =
  api("box")
  stub("box")

proc cylinder*(radius, height: float; alignZ: Align = aCenter): Shape =
  api("cylinder")
  stub("cylinder")

proc cone*(rBottom, rTop, height: float): Shape =
  api("cone")
  stub("cone")

proc sphere*(radius: float): Shape =
  api("sphere")
  stub("sphere")

proc torus*(ringRadius, tubeRadius: float): Shape =
  api("torus")
  stub("torus")

proc text*(txt: string; size: float): Shape =
  ## 2D face (wire/sketch result), extrudable.
  api("text")
  stub("text")
