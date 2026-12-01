import std/os

{.passC: "-I/usr/include/opencascade -std=c++17".}
{.passL: "-lTKernel -lTKMath -lTKBRep -lTKG3d -lTKG2d -lTKGeomBase -lTKPrim -lTKTopAlgo -lTKGeomAlgo -lTKBO".}

type
  GpPnt* {.importcpp: "gp_Pnt", header: "<gp_Pnt.hxx>", byref.} = object
  TopoDS_Shape* {.importcpp: "TopoDS_Shape", header: "<TopoDS_Shape.hxx>", byref.} = object
  GPropGProps* {.importcpp: "GProp_GProps", header: "<GProp_GProps.hxx>", byref.} = object
  BRepPrimAPIMakeBox* {.importcpp: "BRepPrimAPI_MakeBox", header: "<BRepPrimAPI_MakeBox.hxx>", byref.} = object

proc gpPnt*(x, y, z: cdouble): GpPnt
  {.importcpp: "gp_Pnt(@)", constructor, header: "<gp_Pnt.hxx>".}

proc makeBox*(dx, dy, dz: cdouble): BRepPrimAPIMakeBox
  {.importcpp: "BRepPrimAPI_MakeBox(@)", constructor, header: "<BRepPrimAPI_MakeBox.hxx>".}

proc shape*(b: var BRepPrimAPIMakeBox): TopoDS_Shape
  {.importcpp: "Shape", header: "<BRepPrimAPI_MakeBox.hxx>".}

proc gPropGProps*(): GPropGProps
  {.importcpp: "GProp_GProps(@)", constructor, header: "<gp_Pnt.hxx>".}

proc mass*(p: GPropGProps): cdouble {.importcpp: "Mass", header: "<GProp_GProps.hxx>".}

proc volumeProperties*(s: TopoDS_Shape, p: var GPropGProps)
  {.importcpp: "BRepGProp::VolumeProperties(@)", header: "<BRepGProp.hxx>".}

var box = makeBox(10, 20, 30)
var props = gPropGProps()
volumeProperties(box.shape(), props)
echo "box volume: ", props.mass()  # expect 6000
