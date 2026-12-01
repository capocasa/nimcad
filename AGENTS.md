# AGENTS.md — implementing nimcad functionality

You are an AI implementer working on **nimcad**: a programmatic B-rep CAD
library in Nim on OCCT. The API surface is already designed and stubbed.
Your job is to wire stubs to OCCT — **only as usage demands** — following
the conventions below exactly.

## The prime directive: implement only what has been used

- Do NOT implement stubs speculatively. Do not refactor toward future
  features. The stubs ARE the backlog; `dumpUsage()` output from real usage
  is the only implementation order.
- If the user asks for a model that needs an unimplemented proc, implement
  that proc (and only its direct kernel dependencies), then rerun.
- If an implementation requires new API not present in the stubs, stop and
  propose the signature to the user before writing it. API design is the
  user's; kernel wiring is yours.

## Repository layout

- `src/nimcad/*.nim` — the API modules. Stub procs use the `stub("name")`
  template from `core.nim`; replace the stub call with the real
  implementation, KEEPING the `api("name")` call so usage tracking survives.
- `tests/smoke.nim` — the proven raw-binding pattern. Read it first; copy
  its style.
- `examples/plate.nim` — models written in the final API style. These must
  never break: they are the API contract.
- `tests/` — put a new `tests/occt_<procname>.nim` next to each wired proc.
- `VENDOR.md` — OCCT location, versions, license. Read before touching
  build config.

## Binding conventions (from tests/smoke.nim — do not deviate)

- Backend is always `nim cpp`. Never generate `importc` bindings for OCCT.
- Headers/flags live in exactly one place (currently `tests/smoke.nim`;
  move to `src/nimcad/occt.nim` as soon as there are >2 wired procs):
  `{.passC: "-I/usr/include/opencascade -std=c++17".}` (or the
  `~/3/occt-install` path once the 8.0.2 build is installed), and `passL`
  with capital-TK libs: `-lTKernel -lTKMath -lTKBRep -lTKG3d -lTKG2d
  -lTKGeomBase -lTKPrim -lTKTopAlgo -lTKGeomAlgo -lTKBO ...`. OCCT 7.9 and
  8.0 must never be linked into one binary.
- C++ classes: `type Foo* {.importcpp: "Foo", header: "<Foo.hxx>", byref.} = object`
  in a single `type` section; constructors as procs with
  `{.importcpp: "Foo(@)", constructor.}`; methods take the receiver as the
  first arg — receivers passed to mutable C++ methods must be `var` (this
  bit us once; if Nim complains "immutable", make the local `var`).
- Static C++ methods: `{.importcpp: "Class::Method(@)".}`.
- OCCT exception safety: wrap every OCCT call that can throw
  (`Standard_Failure`) in a try/except at the Nim boundary and raise
  `NimcadError` with the OCCT message text. Never let a C++ exception cross
  into Nim code unwrapped.
- OCCT objects are refcounted (`opencascade::handle<T>`); prefer binding
  the value-type classes first (`TopoDS_Shape` is a value). If a `Handle`
  is needed, follow the forum-proven pattern:
  `{.importcpp: "opencascade::handle<T>", byref, pure, inheritable.}`.

## Implementation protocol (per proc)

1. `grep stub src/nimcad/` and read `dumpUsage()` output to identify the
   target proc and its call context in `examples/` and user models.
2. Find the OCCT classes for the job. Primary references: the installed
   headers under `/usr/include/opencascade/` (grep them directly — the
   class name usually contains the operation), and the OCCT docs at
   occt3d.com / the doxygen in the source tree. Do not guess class or
   method names; verify in headers.
3. Add minimal bindings to `occt.nim` (or the module if only used there —
   prefer `occt.nim` once in doubt; no duplicate bindings across modules).
4. Replace the `stub("...")` call with the implementation. Keep
   `api("...")`.
5. Write `tests/occt_<procname>.nim` that:
   - builds a shape with ALREADY-implemented procs where possible,
   - exercises the new proc,
   - asserts a numeric ground truth (volume, bounding box, validity)
     computed by hand. Example: `box(10,20,30)` must have `volume == 6000.0`.
   - asserts `isValid()` on any shape-producing operation.
6. Run: `nim cpp --path:src -r tests/occt_<procname>.nim` — must pass.
7. Run the full contract: `nim cpp --path:src -r examples/plate.nim`.
   It must get further than before (next stub reached or complete), and
   previously passing assertions must still pass. If wiring broke an
   earlier test, fix your binding — do not adjust the test's ground truth.
8. Only when green: report which proc was wired, its OCCT classes, and the
   test's numeric assertion.

## Verification rules

- Never claim a proc is implemented without its test passing with a
  hand-computed number. "It compiled and ran" is not verification.
- Geometry bugs are silent. Cross-check: volume of a cut = A − B (when
  disjoint), fillet removes volume, etc.
- If an OCCT operation fails at runtime (fillet on complex geometry
  especially), report the exact `Standard_Failure` message and the shape
  it failed on. Do not silently skip, default, or swallow.

## Style rules

- Match existing module style: docstring at top, `import core` first,
  procs with `*` export and doc comments, no comments narrating the obvious.
- Nim naming: camelCase procs, PascalCase types, all OCCT bindings keep
  C++ names with Nim-flavored aliases (`BRepPrimAPIMakeBox` / `makeBox`).
- No defensive bloat: no options/flags the stubs don't declare, no
  fallbacks, no dead code, no TODOs. A proc is wired or it isn't.
- No new dependencies. No build system changes without explicit user ask.

## Known traps

- `stub()` template: the string must match the doc-visible operation name
  used in `usedApis` before your change — usage continuity matters.
- `{.byref.}` on OCCT value types is load-bearing: without it Nim passes
  by value and `TopoDS_Shape` identity/flags get corrupted silently.
- `gp_` classes (gp_Pnt, gp_Ax1, gp_Dir, gp_Trsf) are cheap values;
  construct at call sites, don't cache.
- Angles are degrees in our API and radians in OCCT trig — convert once,
  at the boundary.
- Never link both OCCT 7.9 (`/usr/lib`) and 8.0 (`~/3/occt-install`) —
  instant segfault. One `passL` source of truth.
