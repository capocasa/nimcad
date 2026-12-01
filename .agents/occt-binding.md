# OCCT binding and kernel wiring

Covers `src/nimcad/*.nim` (kernel wiring) and raw OCCT bindings.

## Protocol per proc

1. `grep stub src/nimcad/` and read `dumpUsage()` output. Stubs are the
   backlog; usage is the implementation order.
2. Find OCCT classes in the installed headers under `/usr/include/opencascade/`
   (grep directly; the class name usually contains the operation). Do not
   guess names — verify in headers.
3. Add minimal bindings; prefer centralizing in one module. No duplicate
   bindings across modules.
4. Replace `stub("...")` with the implementation, KEEPING the `api("...")`
   call so usage tracking survives. The stub string must match the
   doc-visible operation name — usage continuity matters.
5. Write `tests/occt_<procname>.nim` asserting a hand-computed numeric
   ground truth (volume, bbox, validity). "It compiled and ran" is not
   verification; geometry bugs are silent. Cross-check identities:
   volume of a cut = A − B when disjoint, fillet removes volume.
6. If OCCT throws (`Standard_Failure`), report the exact message and the
   shape it failed on. Never swallow.

## Binding conventions

- Backend always `nim cpp`. No `importc` for OCCT.
- Flags in one place: `{.passC: "-I/usr/include/opencascade -std=c++17".}`
  plus `passL` with capital-TK libs.
- C++ classes: `type Foo* {.importcpp: "Foo", header: "<Foo.hxx>", byref.} = object`
  in one `type` section; constructors `{.importcpp: "Foo(@)", constructor.}`;
  static methods `{.importcpp: "Class::Method(@)".}`.
- Receivers passed to mutable C++ methods must be `var` in Nim.
- OCCT exception safety: wrap throwable calls at the Nim boundary; raise
  `NimcadError` with the OCCT message. Never let a C++ exception cross.
- OCCT objects are refcounted (`opencascade::handle<T>`); bind value-type
  classes first.

## Known traps

- `{.byref.}` on OCCT value types is load-bearing — without it Nim passes by
  value and `TopoDS_Shape` identity/flags corrupt silently.
- `gp_` value classes (gp_Pnt, gp_Ax1, gp_Dir, gp_Trsf): construct at call
  sites, don't cache.
- Angles: degrees in our API, radians in OCCT trig — convert once at the
  boundary.
- Never link OCCT 7.9 (`/usr/lib`) and 8.0 together — instant segfault. One
  `passL` source of truth.
- Model scripts built by the viewer's auto-rebuild use
  `nim cpp --mm:arc --path:src -r <model>` and will NOT have OCCT
  `passC/passL` — scripts using OCCT-backed procs fail there with
  NotWiredError. For cache-based viewer testing, write the cache directly
  (see `.agents/headless-testing.md`).
