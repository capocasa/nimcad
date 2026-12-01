## Rendering: exact B-rep -> mesh -> software-rasterized PNG.
## No OpenGL, no window system — headless, one PNG per call.

import std/[math, os]
import core

proc stbiWritePng*(path: cstring, w, h, comp: cint, data: ptr uint8, stride: cint): cint
  {.importc: "stbi_write_png", header: "stb_image_write.h".}

# ---------------------------------------------------------------- OCCT bindings

const occtInc* = "/usr/include/opencascade"

{.passC: "-I" & occtInc & " -std=c++17".}
{.passL: "-L/usr/lib -lTKernel -lTKMath -lTKBRep -lTKG3d -lTKG2d -lTKGeomBase " &
  "-lTKPrim -lTKTopAlgo -lTKGeomAlgo -lTKBO -lTKMesh".}

{.passC: "-I" & currentSourcePath.parentDir & "/vendor".}
{.passC: "-DSTB_IMAGE_WRITE_IMPLEMENTATION".}

type
  TopAbsShapeEnum* {.importcpp: "TopAbs_ShapeEnum",
      header: "<TopAbs_ShapeEnum.hxx>", pure, size: sizeof(cint).} = enum
    topAbsFace = 4

  TopoDSShape* {.importcpp: "TopoDS_Shape", header: "<TopoDS_Shape.hxx>",
      byref.} = object

  TopoDSFace* {.importcpp: "TopoDS_Face", header: "<TopoDS_Face.hxx>",
      byref.} = object

  TopLocLocation* {.importcpp: "TopLoc_Location", header: "<TopLoc_Location.hxx>",
      byref.} = object

  GpPnt* {.importcpp: "gp_Pnt", header: "<gp_Pnt.hxx>", byref.} = object

  PolyTriangulation* {.importcpp: "Poly_Triangulation",
      header: "<Poly_Triangulation.hxx>", byref.} = object

  PolyTriangle* {.importcpp: "Poly_Triangle", header: "<Poly_Triangle.hxx>",
      byref.} = object

  HTriangulation* {.importcpp: "opencascade::handle<Poly_Triangulation>",
      header: "<Poly_Triangulation.hxx>", byref.} = object

  TopExpExplorer* {.importcpp: "TopExp_Explorer", header: "<TopExp_Explorer.hxx>",
      byref.} = object

  BRepMeshIncrementalMesh* {.importcpp: "BRepMesh_IncrementalMesh",
      header: "<BRepMesh_IncrementalMesh.hxx>", byref.} = object

proc newTopoDSShape*(s: TopoDSShape): ptr TopoDSShape
  {.importcpp: "new TopoDS_Shape(@)", header: "<TopoDS_Shape.hxx>".}

proc topExpExplorer*(s: TopoDSShape, kind: TopAbsShapeEnum): TopExpExplorer
  {.importcpp: "TopExp_Explorer(@)", constructor, header: "<TopExp_Explorer.hxx>".}

proc more*(e: var TopExpExplorer): bool {.importcpp: "More", header: "<TopExp_Explorer.hxx>".}
proc next*(e: var TopExpExplorer) {.importcpp: "Next", header: "<TopExp_Explorer.hxx>".}
proc current*(e: var TopExpExplorer): TopoDSShape {.importcpp: "Current", header: "<TopExp_Explorer.hxx>".}

proc toFace*(s: TopoDSShape): TopoDSFace
  {.importcpp: "TopoDS::Face(@)", header: "<TopoDS.hxx>".}

proc triangulation*(f: TopoDSFace, loc: var TopLocLocation): HTriangulation
  {.importcpp: "BRep_Tool::Triangulation(@)", header: "<BRep_Tool.hxx>".}

proc nbNodes*(h: HTriangulation): cint =
  {.emit: "result = (NI32) (*`h`) ->NbNodes();".}

proc node*(h: HTriangulation, i: cint): GpPnt =
  {.emit: "result = (*`h`) ->Node(`i`);".}

proc nbTriangles*(h: HTriangulation): cint =
  {.emit: "result = (NI32) (*`h`) ->NbTriangles();".}

proc triangle*(h: HTriangulation, i: cint): PolyTriangle =
  {.emit: "result = (*`h`) ->Triangle(`i`);".}

proc value*(t: PolyTriangle, i: cint): cint
  {.importcpp: "Value", header: "<Poly_Triangle.hxx>".}

proc x*(p: GpPnt): cdouble {.importcpp: "X", header: "<gp_Pnt.hxx>".}
proc y*(p: GpPnt): cdouble {.importcpp: "Y", header: "<gp_Pnt.hxx>".}
proc z*(p: GpPnt): cdouble {.importcpp: "Z", header: "<gp_Pnt.hxx>".}

proc meshShape*(s: TopoDSShape, deflection: cdouble): BRepMeshIncrementalMesh
  {.importcpp: "BRepMesh_IncrementalMesh(@)", constructor,
   header: "<BRepMesh_IncrementalMesh.hxx>".}

proc isDone*(m: BRepMeshIncrementalMesh): bool {.importcpp: "IsDone", header: "<BRepMesh_IncrementalMesh.hxx>".}

# ---------------------------------------------------------------- rasterizer

type
  Vec3* = tuple[x, y, z: float]
  TriMesh* = object
    tris*: seq[(Vec3, Vec3, Vec3)]
    minV*, maxV*: Vec3

proc `-`(a, b: Vec3): Vec3 = (a.x - b.x, a.y - b.y, a.z - b.z)
proc cross(a, b: Vec3): Vec3 =
  (a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
proc dot(a, b: Vec3): float = a.x * b.x + a.y * b.y + a.z * b.z
proc norm(a: Vec3): Vec3 =
  let l = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
  if l == 0: (0.0, 0.0, 0.0) else: (a.x / l, a.y / l, a.z / l)

proc triangulate*(s: Shape; tolerance = 0.1): TriMesh =
  ## Mesh the exact B-rep at `tolerance` (model units). Raises on failure.
  api("triangulate")
  doAssert s.kind == skSolid and s.handle != nil, "triangulate: shape has no geometry"
  let t = cast[ptr TopoDSShape](s.handle)[]
  let mesher = meshShape(t, tolerance)
  doAssert mesher.isDone(), "triangulate: meshing failed"
  result.minV = (1e9, 1e9, 1e9)
  result.maxV = (-1e9, -1e9, -1e9)
  var explorer = topExpExplorer(t, topAbsFace)
  while explorer.more():
    let f = explorer.current().toFace()
    var loc: TopLocLocation
    let h = triangulation(f, loc)
    if h.nbNodes() > 0:
      for ti in 1 .. h.nbTriangles():
        let tri = h.triangle(ti)
        var vs: array[3, Vec3]
        for k in 0 ..< 3:
          let p = h.node(tri.value(cint(k + 1)))
          vs[k] = (p.x.float, p.y.float, p.z.float)
          result.minV.x = min(result.minV.x, vs[k].x); result.maxV.x = max(result.maxV.x, vs[k].x)
          result.minV.y = min(result.minV.y, vs[k].y); result.maxV.y = max(result.maxV.y, vs[k].y)
          result.minV.z = min(result.minV.z, vs[k].z); result.maxV.z = max(result.maxV.z, vs[k].z)
        result.tris.add((vs[0], vs[1], vs[2]))
    explorer.next()
  doAssert result.tris.len > 0, "triangulate: no triangulation produced"

proc rasterMesh*(mesh: TriMesh; width, height: int; yaw, pitch, zoom: float): seq[uint8] =
  ## Software-raster the mesh, shaded, from an orbit camera.
  ## yaw/pitch in degrees (pitch 90 = top-down), zoom scales fit-to-window.
  api("rasterMesh")
  let tris = mesh.tris
  doAssert tris.len > 0, "rasterMesh: empty mesh"
  let minV = mesh.minV
  let maxV = mesh.maxV
  let center: Vec3 = ((minV.x + maxV.x) / 2, (minV.y + maxV.y) / 2,
                      (minV.z + maxV.z) / 2)
  var radius = 0.0
  for corner in [minV, maxV]:
    let d = corner - center
    radius = max(radius, sqrt(dot(d, d)))
  radius = max(radius, 1e-6)
  let scale = float(min(width, height)) / (2.1 * radius) * zoom

  let yr = yaw.degToRad
  let pr = pitch.degToRad
  let eye = (sin(yr) * cos(pr), -cos(yr) * cos(pr), sin(pr)).norm
  let up0 = (0.0, 0.0, 1.0)
  let right = cross(up0, eye).norm
  let up = cross(eye, right).norm

  proc project(v: Vec3): (float, float, float) =
    let d = v - center
    (dot(d, right) * scale + width / 2,
     height / 2 - dot(d, up) * scale,
     dot(d, eye))

  var pixels = newSeq[uint8](width * height * 3)
  var zbuf = newSeq[float32](width * height)
  for i in 0 ..< zbuf.len: zbuf[i] = 1e30.float32
  let light = (0.5, 0.3, 0.8).norm

  for (a, b, c) in tris:
    let n = cross(b - a, c - a).norm
    if dot(n, eye) <= 0: continue  # backface
    var (ax, ay, az) = project(a)
    var (bx, by, bz) = project(b)
    var (cx, cy, cz) = project(c)
    let shade = 0.25 + 0.75 * max(0.0, dot(n, light))
    let base = [uint8(200 * shade), uint8(210 * shade), uint8(230 * shade)]
    let minX = max(0, int(min(min(ax, bx), cx)))
    let maxX = min(width - 1, int(max(max(ax, bx), cx)) + 1)
    let minY = max(0, int(min(min(ay, by), cy)))
    let maxY = min(height - 1, int(max(max(ay, by), cy)) + 1)
    let den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
    if den == 0: continue
    for py in minY .. maxY:
      for px in minX .. maxX:
        let fx = px.float + 0.5
        let fy = py.float + 0.5
        let w0 = ((by - cy) * (fx - cx) + (cx - bx) * (fy - cy)) / den
        let w1 = ((cy - ay) * (fx - cx) + (ax - cx) * (fy - cy)) / den
        let w2 = 1.0 - w0 - w1
        if w0 < -0.001 or w1 < -0.001 or w2 < -0.001: continue
        let z = w0 * az + w1 * bz + w2 * cz
        let idx = py * width + px
        if z < zbuf[idx]:
          zbuf[idx] = z.float32
          pixels[idx * 3] = base[0]
          pixels[idx * 3 + 1] = base[1]
          pixels[idx * 3 + 2] = base[2]
  pixels

proc render*(s: Shape; path: string; width = 800; height = 600;
             tolerance = 0.1; yaw = 45.0; pitch = 50.0; zoom = 1.0) =
  ## Mesh the shape at `tolerance` and write a shaded PNG to `path`.
  api("render")
  let pixels = rasterMesh(triangulate(s, tolerance), width, height, yaw, pitch, zoom)
  discard stbiWritePng(path, width.cint, height.cint, 3, addr pixels[0], 0)
  echo "wrote ", path, " (", triangulate(s, tolerance).tris.len, " triangles)"
