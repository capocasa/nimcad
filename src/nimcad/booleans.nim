## Algebra of solids: shapes are values, booleans are operators.
## This is the layer the whole API style hangs on.

import core, placement

proc `+`*(a, b: Shape): Shape =
  ## Fuse.
  api("+ fuse")
  stub("+ fuse")

proc `-`*(a, b: Shape): Shape =
  ## Cut.
  api("- cut")
  stub("- cut")

proc `&`*(a, b: Shape): Shape =
  ## Intersect.
  api("& intersect")
  stub("& intersect")

proc `+=`*(a: var Shape, b: Shape) =
  ## Convenience: fuse in place (a = a + b).
  api("+= fuse")
  a = a + b

proc `-=`*(a: var Shape, b: Shape) =
  api("-= cut")
  a = a - b

proc hull*(a, b: Shape): Shape =
  api("hull")
  stub("hull")

proc mirror*(s: Shape; f: Frame): Shape =
  ## Mirrored copy. `mirror(part, mirrorYZ())`.
  api("mirror")
  stub("mirror")

proc offset*(s: Shape; amount: float): Shape =
  ## Positive grows, negative shrinks (uniform offset of the whole solid).
  api("offset")
  stub("offset")
