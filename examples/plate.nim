## Example model written against the convergence API.
## Exercises most of the surface; run with -d:dumpUsage to print coverage.

import nimcad

proc plate(w, d, h: float): Shape =
  result = box(w, d, h)
  # corner holes: select top-face vertices, drill at each
  result = result.fillet(4.0, result.edges.filterBy(axisZ()).maxAlong(axisZ()))
  result = result.hole(6.0, -1, pos(0, 0, 0))
  # center pocket
  result -= pos(0, 0, h / 2) * box(w / 3, d / 3, h / 2, alignZ = aMin)

proc bracket() =
  var body = box(80, 60, 10)
  body += pos(0, 0, 0) * cylinder(20, 40, alignZ = aMin)
  body -= pos(0, 0, -5) * cylinder(12, 50, alignZ = aMin)
  body = body.fillet(3.0, body.edges.filterBy(axisZ()))
  echo "valid: ", body.isValid()
  echo "volume: ", body.volume()
  body.exportStep("/tmp/bracket.step")

when isMainModule:
  let p = plate(100, 60, 8)
  bracket()
  dumpUsage()
