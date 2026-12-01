## Selectors: name topology by meaning, not by index.
## "the vertical edges on the top face" not "edge 14".

import core

type
  Selector* = object
    ## Lazy predicate over topology; composed with `&`-like filters.
    label: string

  Axis* = object
    direction*: tuple[x, y, z: float]

proc axisX*(): Axis = api("axisX"); Axis(direction: (1.0, 0.0, 0.0))
proc axisY*(): Axis = api("axisY"); Axis(direction: (0.0, 1.0, 0.0))
proc axisZ*(): Axis = api("axisZ"); Axis(direction: (0.0, 0.0, 1.0))

proc edges*(s: Shape): Selector =
  api("edges")
  stub("edges")

proc faces*(s: Shape): Selector =
  api("faces")
  stub("faces")

proc vertices*(s: Shape): Selector =
  api("vertices")
  stub("vertices")

proc filterBy*(sel: Selector; ax: Axis): Selector =
  ## Elements parallel to `ax` (edges) or normal to it (faces).
  api("filterBy axis")
  stub("filterBy axis")

proc groupBy*(sel: Selector; ax: Axis): seq[Selector] =
  ## Split into groups by coordinate along `ax`; groups ordered low->high.
  api("groupBy")
  stub("groupBy")

proc maxAlong*(sel: Selector; ax: Axis): Selector =
  ## The elements at the extreme along `ax` (e.g. top face).
  api("maxAlong")
  stub("maxAlong")

proc minAlong*(sel: Selector; ax: Axis): Selector =
  api("minAlong")
  stub("minAlong")

proc apply*(s: Shape; sel: Selector): Shape =
  ## Materialize a selection (diagnostics, measuring, building on a face).
  api("apply selector")
  stub("apply selector")
