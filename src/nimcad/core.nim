## Core types: Shape, usage tracking, the "not yet wired" error.

import std/sets

type
  Shape* = ref object
    ## An exact B-rep solid/sheet/curve. Opaque until OCCT is wired in.
    kind*: ShapeKind
    handle*: pointer   # TopoDS_Shape once wired

  ShapeKind* = enum
    skEmpty, skSolid, skShell, skFace, skWire, skEdge, skVertex

  NimcadError* = object of CatchableError
  NotWiredError* = object of NimcadError
    ## Raised by stub procs: the API exists, the OCCT call does not yet.

var usedApis*: HashSet[string]

template api*(name: static string) =
  usedApis.incl(name)

template stub*(name: static string) =
  ## Every stubbed proc: records usage, then fails loudly.
  api(name)
  raise newException(NotWiredError,
    "nimcad: `" & name & "` is API-only, OCCT call not implemented yet")

proc emptyShape*(): Shape =
  api("emptyShape")
  Shape(kind: skEmpty)

proc volume*(s: Shape): float =
  ## Exact volume via GProp. The canonical "is it wired" test.
  stub("volume")

proc isValid*(s: Shape): bool =
  ## BRepCheck_Analyzer. A model is only done when everything is valid.
  stub("isValid")
