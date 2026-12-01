## Preview mesh cache: the wire format between model scripts and the viewer.
## A model run writes a mesh; the viewer watches the file and reloads.

import std/[os, streams]
import core, render

const cacheMagic = "NIMCADTRI1"

proc previewCachePath*(): string =
  ## Where model scripts drop the mesh and the viewer looks for it.
  api("previewCachePath")
  getEnv("NIMCAD_CACHE", getHomeDir() / ".cache" / "nimcad" / "preview.tri")

proc readT*(s: Stream, dummy: typedesc[float32]): float32 =
  var v: float32
  s.read(v)
  v

proc saveMesh*(mesh: TriMesh; path: string) =
  api("saveMesh")
  let dir = splitFile(path).dir
  if not dirExists(dir):
    createDir(dir)
  # atomic write: temp + move, so the viewer never sees a half file
  let tmp = path & ".tmp"
  var s = newFileStream(tmp, fmWrite)
  doAssert s != nil, "saveMesh: cannot write " & tmp
  s.write(cacheMagic)
  s.write uint32(mesh.tris.len)
  for (a, b, c) in mesh.tris:
    for v in [a, b, c]:
      s.write float32(v.x); s.write float32(v.y); s.write float32(v.z)
  s.write float32(mesh.minV.x); s.write float32(mesh.minV.y); s.write float32(mesh.minV.z)
  s.write float32(mesh.maxV.x); s.write float32(mesh.maxV.y); s.write float32(mesh.maxV.z)
  s.close()
  moveFile(tmp, path)

proc loadMesh*(path: string): TriMesh =
  api("loadMesh")
  var s = newFileStream(path, fmRead)
  doAssert s != nil, "loadMesh: cannot read " & path
  let magic = s.readStr(cacheMagic.len)
  doAssert magic == cacheMagic, "loadMesh: bad cache file (got " & magic & ")"
  var n: uint32
  s.read(n)
  var a, b, c: Vec3
  for i in 0 ..< int(n):
    a.x = readT(s, float32); a.y = readT(s, float32); a.z = readT(s, float32)
    b.x = readT(s, float32); b.y = readT(s, float32); b.z = readT(s, float32)
    c.x = readT(s, float32); c.y = readT(s, float32); c.z = readT(s, float32)
    result.tris.add((a, b, c))
  result.minV.x = readT(s, float32); result.minV.y = readT(s, float32); result.minV.z = readT(s, float32)
  result.maxV.x = readT(s, float32); result.maxV.y = readT(s, float32); result.maxV.z = readT(s, float32)
  s.close()

proc writePreview*(s: Shape; tolerance = 0.1) =
  ## Model scripts call this at the end of main(): mesh + drop into the cache.
  api("writePreview")
  saveMesh(triangulate(s, tolerance), previewCachePath())
