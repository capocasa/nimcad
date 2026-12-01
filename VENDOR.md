# OCCT dependency

- **Effective version for nimcad: OCCT 8.0.2**, built from source.
  - Source: `~/3/occt` (shallow clone at tag `V8_0_2`, ~351 MB)
  - Build: `~/3/occt/build` (ninja, Release, shared, modeling + STEP only;
    visualization/framework/3rd-party deps off)
  - Install: `~/3/occt-install` — headers `include/opencascade`,
    libs `lib/libTK*.so`; install rpath already set.
  - Reproduce:
    `git clone --depth 1 --branch V8_0_2 https://github.com/Open-Cascade-SAS/OCCT.git`
    then cmake/ninja as recorded in `~/3/occt/build/CMakeCache.txt`
    (~35 min on this machine).
- **System OCCT is 7.9.3** (Arch `extra` 1:7.9.3-4 — that IS current for Arch;
  upstream Arch holds 8.0 back for dependent rebuilds). Do NOT link nimcad
  against 7.9 and 8.0 in one process — ABI incompatible, would crash. Point
  nimcad at `~/3/occt-install` via `-I`/`-L` + rpath only, never
  `LD_LIBRARY_PATH`.
- **Binding style:** `nim cpp` + `{.importcpp.}` directly against the C++
  ABI, no wrapper. Working pattern in `tests/smoke.nim` (retarget passC/passL
  from `/usr/include/opencascade`, `/usr/lib` to `~/3/occt-install/...` once
  8.0.2 install completes; lib names stay capital `TK*`).
- **License:** LGPL-2.1 + OCCT exception (proprietary use and static linking
  permitted; only OCCT modifications must be shared).
