## Features: fillets, chamfers, shells, holes — applied through selectors.

import core, selectors, placement

proc fillet*(s: Shape; radius: float; sel: Selector): Shape =
  api("fillet")
  stub("fillet")

proc chamfer*(s: Shape; size: float; sel: Selector): Shape =
  api("chamfer")
  stub("chamfer")

proc shell*(s: Shape; wallThickness: float; openFaces: Selector): Shape =
  ## Hollow with openings; pass no selector for a fully enclosed shell.
  api("shell")
  stub("shell")

proc hole*(s: Shape; diameter, depth: float; at: Frame): Shape =
  ## Drilled hole along Z at `at`; through-all when depth <= 0.
  api("hole")
  stub("hole")

proc extrude*(profile: Shape; height: float): Shape =
  ## Linear extrusion of a 2D face/wire.
  api("extrude")
  stub("extrude")

proc revolve*(profile: Shape; ax: Axis; degrees: float = 360): Shape =
  api("revolve")
  stub("revolve")

proc loft*(profiles: seq[Shape]): Shape =
  api("loft")
  stub("loft")
