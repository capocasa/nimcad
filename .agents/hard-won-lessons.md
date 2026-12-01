# Hard-won lessons (cross-cutting)

Failure history from this repo. Read before changing viewer or camera code;
each of these shipped as a wrong fix at least once.

## 1. Ground truth over inferred state

`window.size` (toolkit state) silently diverged from the real X window size
after resizes. Everything derived from it — swapchain recreation, camera
aspect — was wrong and stayed wrong through two "fixes". **Query the
system's actual state** (`caps.currentExtent`) instead of a cached toolkit
value. Symptom signature: stale/old image shown in a new-sized window.

## 2. Stateless recomputation beats incremental updates

Every camera-drift bug came from applying a correction incrementally onto
already-corrected state: recenter shifts accumulated onto a shifted focal,
resize scalings multiplied up. The fix pattern: track the immutable
reference (bbox `center`), and recompute the derived value absolutely from
parameters each time it's needed. If values "drift" or behave "randomly",
look for incremental application of a context-dependent correction.

## 3. Depth-dependent corrections must be re-solved when depth changes

Perspective centering depends on camera distance and aspect. Any fix that
solves it "once" (at fit time) is wrong as soon as the user zooms or
resizes. Rule: whenever an input to a solved quantity changes, re-solve;
the solver is O(8), cheap.

## 4. Closed forms can oscillate; monotone + bisection always converges

The one-shot centering formula picked the "extreme" corners in linear view
space, but screen position is x/depth — extremes differ under perspective —
and fixed-point iteration cycled when extreme corners swapped. The NDC
midpoint is monotone in the shift; bisection on it is bulletproof. When an
iterative numeric fix "mostly works", check whether the objective is
monotone and just bisect.

## 5. Swap axes and transposed matrices: verify against the real pipeline

- Horizontal frustum limit is `tan(fov/2)*aspect`, vertical is `tan(fov/2)`.
  Swapped, it passes wide windows and fails tall ones.
- vmath's `Mat4 * Vec4` multiplies by the TRANSPOSE of the stored matrix.
  The viewer compensates when uploading push constants. Any test doing
  camera math must multiply explicitly row-major or it tests the wrong
  projection — a test bug that looks exactly like a code bug.

## 6. Don't trust "it compiles"; don't trust your own analysis either

The stretch bug survived two analytically-correct-sounding fixes. It died
only when a screenshot showed the stretched image. For anything visual or
interactive: render it headless and look (`.agents/headless-testing.md`).
For anything numeric: assert the number (`tests/viewcam_test.nim`).

## 7. Two-sided state machines need both sides covered

The viewer's camera init had one path (cache present) fixed and one path
(cache empty, mesh arrives later) left at zero-initialized state. Enumerate
arrival orders explicitly and cover each with `haveCam`-style flags; a
"first" event is a distinct state, not just a normal event.

## 8. Symptom vocabulary → likely culprit (viewer)

- "zoomed into nothing / grey / stretched" → swapchain extent vs window
  mismatch (`.agents/viewer-vulkan.md`).
- "camera points nowhere at startup" → first-mesh framing path.
- "drifts / random when I zoom" → incremental correction applied onto
  shifted state.
- "cutoff on one axis only, depends on window shape" → aspect in the wrong
  frustum slot.
- "centered after fit, off-center after zoom" → centering not re-solved on
  dist change.
