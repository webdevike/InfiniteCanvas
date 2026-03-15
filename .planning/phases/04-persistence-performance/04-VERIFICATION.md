---
phase: 04-persistence-performance
verified: 2026-03-15T23:59:00Z
status: human_needed
score: 14/14 must-haves verified (automated); 1 truth requires human confirmation
re_verification: false
human_verification:
  - test: "Draw strokes, kill the app, relaunch — verify all strokes reappear"
    expected: "All previously drawn strokes appear on the canvas exactly as drawn"
    why_human: "restoreCanvas() wiring is structurally correct but DB I/O and Metal render on a real/simulated device cannot be confirmed without running on macOS with Xcode"
  - test: "Two-finger tap after drawing several strokes"
    expected: "The most recently drawn stroke disappears"
    why_human: "Gesture recognizer wiring requires iOS runtime; UITapGestureRecognizer numberOfTouchesRequired=2 cannot fire on Linux CI"
  - test: "Three-finger tap after an undo"
    expected: "The last undone stroke reappears"
    why_human: "Redo path uses async Task re-save + replaceID; correctness under real DB round-trip needs runtime verification"
  - test: "Draw a new stroke after redo is available, then three-finger tap"
    expected: "Three-finger tap does nothing (redo stack is empty)"
    why_human: "commitStroke clears redoCache — verify this branch in live session"
  - test: "Zoom out far (pinch to very small zoom < 0.1) with many strokes"
    expected: "Strokes still render; no crash; frame rate remains smooth (LOD active)"
    why_human: "LOD simplification and ViewportCuller sub-pixel cull need a real draw loop to confirm correctness at scale"
---

# Phase 4: Persistence + Performance Verification Report

**Phase Goal:** The canvas survives app launches, drawing remains performant at scale (thousands of strokes), and users can undo and redo stroke-by-stroke
**Verified:** 2026-03-15T23:59:00Z
**Status:** human_needed — all automated checks passed; 5 runtime behaviors require device/simulator confirmation
**Re-verification:** No — initial verification

---

## Goal Achievement

### Observable Truths

| # | Truth | Status | Evidence |
|---|-------|--------|----------|
| 1 | A completed stroke can be saved to SQLite and read back identically | VERIFIED | `StrokeDatabase.saveStroke` inserts both `strokes` + `strokes_rtree`; `loadAllStrokes` JOINs them; 348-line test suite covers round-trips |
| 2 | R-tree viewport query returns only strokes overlapping the query rectangle | VERIFIED | `loadStrokes(in:)` uses rtree_i32 overlap condition with scaled Int32 coordinates; spatial logic verified in `PersistenceTests.swift` |
| 3 | BLOB encode/decode round-trips StrokePoint arrays without data loss | VERIFIED | `encodePoints` packs 20 bytes/point (x:Double 8B, y:Double 8B, pressure:Float 4B); `decodePoints` unpacks identically with `withUnsafeBytes` |
| 4 | Strokes outside the viewport are excluded before mesh generation | VERIFIED | `rebuildOffscreenTexture` calls `ViewportCuller.isVisible` as the guard before any decode/mesh work; 229-line PerformanceTests confirm cull logic |
| 5 | Strokes whose screen-projected bounding box < 1px are culled | VERIFIED | `ViewportCuller.isVisible` computes `projectedWidth * projectedHeight < 1.0` and returns false |
| 6 | RDP simplification reduces point count at low zoom levels | VERIFIED | `StrokeLOD.simplify` with bucket-based epsilon wired in `rebuildOffscreenTexture` at lines 361-365; epsilon is 0 at full, 2.0/zoom at medium, 5.0/zoom at low |
| 7 | LRU cache evicts the least-recently-used tile when capacity exceeded | VERIFIED | `TileCache.set` evicts via `evictLRU()` when `order.count >= maxTiles`; `touch()` re-inserts at front on access |
| 8 | Two-finger tap undoes the last stroke | VERIFIED (structure) | `undoTap.numberOfTouchesRequired = 2`; `handleUndo` pops `undoRedoStack`, fires async `db.deleteStroke`, calls `rebuildOffscreenTexture` — **runtime confirmation needed** |
| 9 | Three-finger tap redoes the last undone stroke | VERIFIED (structure) | `redoTap.numberOfTouchesRequired = 3`; `handleRedo` re-saves from `redoCache`, calls `replaceID`, calls `rebuildOffscreenTexture` — **runtime confirmation needed** |
| 10 | New stroke after undo clears the redo stack | VERIFIED | `commitStroke(id:)` clears `redoStack`; `draw(in:)` also clears `redoCache.removeAll()` after fire-and-forget save |
| 11 | Strokes persist to SQLite on completion and restore on launch | VERIFIED (structure) | Fire-and-forget `Task { db.saveStroke }` in `draw(in:)` at line 505; `restoreCanvas()` called in `makeUIView` after renderer setup — **runtime confirmation needed** |
| 12 | Offscreen texture rebuilds correctly on undo/redo | VERIFIED (structure) | `rebuildOffscreenTexture` calls `renderer.clearOffscreenTexture()` then `renderer.batchCommit(strokes:)` in a single encoder loop — **runtime confirmation needed** |
| 13 | Only viewport-visible strokes are rendered during offscreen rebuild | VERIFIED | `ViewportCuller.isVisible` called per record before `decodePoints` and mesh generation in `rebuildOffscreenTexture` |
| 14 | Tile cache bounds memory by evicting old tiles | VERIFIED | `TileCache<[StrokeRecord]>(maxTiles: 64)` populated in `rebuildOffscreenTexture` per visible tile; LRU eviction automatic |

**Score:** 14/14 truths structurally verified; 5 truths require runtime confirmation

---

## Required Artifacts

| Artifact | Expected | Status | Details |
|----------|----------|--------|---------|
| `InfiniteCanvas/Persistence/StrokeDatabase.swift` | DatabaseActor with SQLite schema, CRUD, R-tree queries | VERIFIED | 264 lines; `actor StrokeDatabase`; rtree_i32 schema; WAL mode; full CRUD |
| `InfiniteCanvas/Persistence/StrokeRecord.swift` | StrokeRecord value type + BLOB encode/decode | VERIFIED | 52 lines; `struct StrokeRecord`; `encodePoints`/`decodePoints` with 20-byte stride |
| `InfiniteCanvasTests/PersistenceTests.swift` | Unit tests for persistence layer (min 80 lines) | VERIFIED | 348 lines — far exceeds minimum |
| `InfiniteCanvas/Performance/ViewportCuller.swift` | AABB viewport overlap test + sub-pixel cull | VERIFIED | 51 lines; `enum ViewportCuller`; `isVisible` static func |
| `InfiniteCanvas/Performance/StrokeLOD.swift` | Ramer-Douglas-Peucker simplification with zoom-based epsilon | VERIFIED | 109 lines; `enum StrokeLOD`; RDP with `perpendicularDistance` |
| `InfiniteCanvas/Performance/TileCache.swift` | LRU tile cache with bounded capacity | VERIFIED | 77 lines; `TileID` struct + `TileCache<T>` class; LRU via dictionary + order array |
| `InfiniteCanvasTests/PerformanceTests.swift` | Unit tests for culling, LOD, LRU (min 80 lines) | VERIFIED | 229 lines — exceeds minimum |
| `InfiniteCanvas/Persistence/UndoRedoStack.swift` | Simple two-array undo/redo stack | VERIFIED | 94 lines; `struct UndoRedoStack`; commit/undo/redo/replaceID/allActiveIDs |
| `InfiniteCanvasTests/UndoRedoTests.swift` | Unit tests for undo/redo stack logic (min 50 lines) | VERIFIED | 166 lines — exceeds minimum |

---

## Key Link Verification

| From | To | Via | Status | Details |
|------|----|-----|--------|---------|
| `StrokeDatabase.swift` | `libsqlite3` | `sqlite3_open`, `sqlite3_prepare_v2`, `sqlite3_bind_blob` | VERIFIED | `import SQLite3`; all three patterns present in file |
| `StrokeRecord.swift` | `StrokePoint.swift` | BLOB encoding of (x: Double, y: Double, pressure: Float) | VERIFIED | `withUnsafeBytes(of: p.x)`, `p.y`, `p.pressure` pack loop at lines 30-34 |
| `ViewportCuller.swift` | `Camera.swift` | `camera.z` for screen-space projection | VERIFIED | `(strokeMinX - camera.x) * camera.z` at line 30; `camera.y`, `camera.z` used |
| `StrokeLOD.swift` | `simd` | `SIMD2<Double>` point arrays | VERIFIED | `import simd`; `[SIMD2<Double>]` parameter types throughout |
| `CanvasMetalView.swift` | `StrokeDatabase.swift` | `database.saveStroke` via fire-and-forget Task | VERIFIED | `db.saveStroke(points: pointsCopy, isEraser: isEraser)` at line 505 |
| `CanvasMetalView.swift` | `UndoRedoStack.swift` | `undoRedoStack.undo()`/`redo()` in handleUndo/handleRedo | VERIFIED | Lines 192, 216 call `undoRedoStack.undo()` and `undoRedoStack.redo()` |
| `CanvasTouchView.swift` | `UITapGestureRecognizer` | Two-finger and three-finger tap recognizers | VERIFIED | `undoTap.numberOfTouchesRequired = 2` (line 69); `redoTap.numberOfTouchesRequired = 3` (line 76); `editingInteractionConfiguration` returns `.none` |
| `Renderer.swift` | `batchCommit` | Single command buffer with multiple draw calls | VERIFIED | `func batchCommit(strokes:)` at line 221; `func clearOffscreenTexture()` at line 258 |
| `CanvasMetalView.swift` | `ViewportCuller.swift` | `ViewportCuller.isVisible` filter before mesh generation | VERIFIED | Called at line 332 in `rebuildOffscreenTexture` |
| `CanvasMetalView.swift` | `StrokeLOD.swift` | `StrokeLOD.simplify` before CurveFitter at low zoom | VERIFIED | Called at line 363 when `lodBucket != .full` |
| `CanvasMetalView.swift` | `TileCache.swift` | `tileCache` populated with visible stroke groups | VERIFIED | `tileCache.set(tileID, value: group)` at line 349 in rebuild path |

---

## Requirements Coverage

| Requirement | Source Plan | Description | Status | Evidence |
|-------------|------------|-------------|--------|---------|
| PERS-01 | 04-01 | Strokes persist to SQLite on completion (background queue) | SATISFIED | Fire-and-forget Task saves via `db.saveStroke` in draw loop; never blocks Metal thread |
| PERS-02 | 04-01 | SQLite R*Tree virtual table for spatial queries | SATISFIED | `rtree_i32` virtual table in schema; `loadStrokes(in:)` uses overlap query |
| PERS-03 | 04-01 | Stroke points stored as packed BLOB | SATISFIED | 20-byte/point encoding with `withUnsafeBytes`; confirmed in StrokeRecord.swift |
| PERS-04 | 04-03, 04-04 | Strokes load on demand per viewport | SATISFIED | `checkViewportLoad()` called from `draw(in:)` with 100ms debounce + 25%/20% threshold |
| PERF-01 | 04-02, 04-04 | R-tree enables viewport culling | SATISFIED | `ViewportCuller.isVisible` wired in `rebuildOffscreenTexture` before mesh generation |
| PERF-02 | 04-02, 04-04 | Sub-pixel bounding box culling | SATISFIED | `projectedWidth * projectedHeight < 1.0` check in ViewportCuller |
| PERF-03 | 04-02, 04-04 | LOD simplification at low zoom | SATISFIED | `StrokeLOD.simplify` applied when `lodBucket != .full` in rebuild path |
| PERF-04 | 04-02, 04-04 | Tile-based LRU memory management | SATISFIED | `TileCache<[StrokeRecord]>(maxTiles: 64)` populated per rebuild with LRU eviction |
| TOOL-03 | 04-03 | Undo with two-finger tap | SATISFIED (structural) | `undoTap.numberOfTouchesRequired = 2`; `handleUndo` deletes from DB + rebuilds texture |
| TOOL-04 | 04-03 | Redo with three-finger tap | SATISFIED (structural) | `redoTap.numberOfTouchesRequired = 3`; `handleRedo` re-saves + rebuilds texture |
| UX-02 | 04-03, 04-04 | Drawing preserved across app launches | SATISFIED (structural) | `restoreCanvas()` called in `makeUIView`; loads all strokes and calls `rebuildOffscreenTexture` |

**No orphaned requirements.** All 11 requirement IDs claimed across plans are accounted for. REQUIREMENTS.md traceability table lists the same 11 IDs under Phase 4.

---

## Anti-Patterns Found

No blocker or warning anti-patterns detected.

| File | Line | Pattern | Severity | Impact |
|------|------|---------|----------|--------|
| `StrokeRecord.swift` | 44 | `return []` | Info | Legitimate guard: returns empty array when BLOB length is not a multiple of 20 — not a stub |
| `CanvasMetalView.swift` | 591 | `return []` | Info | Legitimate guard: empty widths when smoothedCount or originalCount is 0 — not a stub |

---

## Human Verification Required

All five items below are required to confirm the behavioral half of the phase goal. The code wiring is correct; these tests confirm it works end-to-end under the iOS runtime.

### 1. Canvas Persists Across App Kill

**Test:** Draw 5-10 strokes. Kill the app (Cmd+Shift+H twice, swipe up). Relaunch.
**Expected:** All strokes reappear on the canvas exactly as drawn.
**Why human:** `restoreCanvas()` → `db.loadAllStrokes()` → `rebuildOffscreenTexture()` chain is structurally wired, but requires a real SQLite write-read cycle and Metal render to confirm.

### 2. Two-Finger Tap Undoes Last Stroke

**Test:** Draw 3 strokes. Two-finger tap once.
**Expected:** The most recently drawn stroke disappears.
**Why human:** UITapGestureRecognizer with `numberOfTouchesRequired = 2` requires iOS gesture dispatch to fire `handleUndo`.

### 3. Three-Finger Tap Redoes Last Undone Stroke

**Test:** After undoing a stroke, three-finger tap.
**Expected:** The undone stroke reappears.
**Why human:** Redo involves an async DB re-save with a new row ID and `replaceID` stack fixup. Requires runtime to confirm the async chain completes correctly.

### 4. New Stroke Clears Redo Availability

**Test:** Undo two strokes, draw one new stroke, then three-finger tap.
**Expected:** Three-finger tap does nothing — redo stack is empty.
**Why human:** `commitStroke` clearing `redoStack` and `redoCache.removeAll()` need to be verified under the actual gesture flow.

### 5. LOD and Culling at Extreme Zoom-Out

**Test:** Draw 50+ strokes. Pinch out to zoom < 0.1. Pan around.
**Expected:** Drawing remains smooth; strokes either render or are culled; no crash.
**Why human:** `StrokeLOD.bucket(zoom:)` returns `.low` and epsilon = 5.0/zoom; ViewportCuller removes off-screen strokes. Combined behavior under Metal render loop requires device confirmation.

---

## Structural Observations

**Positive patterns confirmed:**
- All DB access is actor-isolated — no SQLite calls can reach the Metal draw thread
- `batchCommit` creates a single MTLRenderCommandEncoder for N-stroke rebuilds (verified in Renderer.swift)
- `checkViewportLoad()` is properly debounced (100ms guard + percentage threshold)
- `require(toFail: panGesture)` on `undoTap` prevents accidental undo during two-finger pan
- `editingInteractionConfiguration = .none` suppresses the iOS system undo badge
- `replaceID(old:new:)` correctly handles stale IDs after redo re-saves with a new DB rowid
- All test files substantially exceed minimum line requirements (348, 229, 166 lines)
- All 8 commits are present in git history and match plan task descriptions

**One structural note:**
The `saveStroke` method on `StrokeDatabase` is declared as `throws` (not `async throws`) in the actor definition. Callers use `await db.saveStroke(...)` which is correct for Swift actors — the `async` is implicit on actor methods called from outside the actor. This is intentional and correct Swift concurrency.

---

_Verified: 2026-03-15T23:59:00Z_
_Verifier: Claude (gsd-verifier)_
