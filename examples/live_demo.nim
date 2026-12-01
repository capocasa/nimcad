## Demo model for the live viewer: builds a solid and drops its mesh
## into the preview cache. Run tools/nimcad_view.nim examples/live_demo.nim
## and edit this file — the viewer picks up the change.

import std/os
import nimcad
import nimcad/[render, preview]

{.passC: "-I/usr/include/opencascade -std=c++17".}
{.passL: "-L/usr/lib -lTKernel -lTKMath -lTKBRep -lTKG3d -lTKG2d -lTKGeomBase " &
  "-lTKPrim -lTKTopAlgo -lTKGeomAlgo -lTKBO".}

type
  BRepPrimAPIMakeBox* {.importcpp: "BRepPrimAPI_MakeBox",
      header: "<BRepPrimAPI_MakeBox.hxx>", byref.} = object

proc makeBox*(dx, dy, dz: cdouble): BRepPrimAPIMakeBox
  {.importcpp: "BRepPrimAPI_MakeBox(@)", constructor,
   header: "<BRepPrimAPI_MakeBox.hxx>".}

proc shape*(b: var BRepPrimAPIMakeBox): TopoDSShape
  {.importcpp: "Shape", header: "<BRepPrimAPI_MakeBox.hxx>".}

proc demo(dx, dy, dz: float) =
  var b = makeBox(dx, dy, dz)
  let s = Shape(kind: skSolid, handle: b.shape().newTopoDSShape())
  s.writePreview()

when isMainModule:
  demo(80, 60, 40)
  echo "preview written"
