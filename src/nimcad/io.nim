## I/O: STEP is the deliverable (exact B-rep), STL only for printing.

import core

proc exportStep*(s: Shape; path: string) =
  api("exportStep")
  stub("exportStep")

proc importStep*(path: string): Shape =
  api("importStep")
  stub("importStep")

proc exportStl*(s: Shape; path: string; tolerance: float = 0.001) =
  api("exportStl")
  stub("exportStl")
