# nimcad — programmatic CAD on OCCT, convergence-API style.
# Stubs only: every proc raises "not implemented" until wired to OCCT.
# `dumpUsage()` reports which API surface has actually been exercised.

import std/sets
import nimcad/[core, placement, primitives, booleans, selectors, features, io, preview]
export core, placement, primitives, booleans, selectors, features, io, preview

proc dumpUsage*() =
  ## Call at program end to list every API entry point your models have used.
  for name in usedApis:
    echo "used: ", name
