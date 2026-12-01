import std/os
import ../src/nimcad/[core, render, primitives]

{.passC: "-I/usr/include/opencascade -std=c++17".}
{.passL: "-L/usr/lib -lTKernel -lTKMath -lTKBRep -lTKG3d -lTKG2d -lTKGeomBase -lTKPrim -lTKTopAlgo -lTKGeomAlgo -lTKBO".}

type
  BRepPrimAPIMakeBox* {.importcpp: "BRepPrimAPI_MakeBox",
      header: "<BRepPrimAPI_MakeBox.hxx>", byref.} = object

proc makeBox*(dx, dy, dz: cdouble): BRepPrimAPIMakeBox
  {.importcpp: "BRepPrimAPI_MakeBox(@)", constructor,
   header: "<BRepPrimAPI_MakeBox.hxx>".}

proc shape*(b: var BRepPrimAPIMakeBox): TopoDSShape
  {.importcpp: "Shape", header: "<BRepPrimAPI_MakeBox.hxx>".}

proc main =
  var b = makeBox(10, 20, 30)
  let s = Shape(kind: skSolid, handle: b.shape().newTopoDSShape())
  s.render("/tmp/nimcad_box.png")
  doAssert fileExists("/tmp/nimcad_box.png")
  echo "OK"

main()
