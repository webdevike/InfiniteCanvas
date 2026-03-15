# Phase 4: Persistence + Performance - Research

**Researched:** 2026-03-15
**Domain:** SQLite R-tree persistence, spatial culling, LOD simplification, LRU tile cache, undo/redo gestures
**Confidence:** HIGH

---

<phase_requirements>
## Phase Requirements

| ID | Description | Research Support |
|----|-------------|-----------------|
| PERS-01 | Strokes persist to SQLite database on completion (background queue) | SQLite C API via `libsqlite3` built into iOS; `DispatchQueue` or Swift actor for background writes |
| PERS-02 | SQLite R*Tree virtual table enables spatial queries for viewport loading | `rtree_i32` CREATE VIRTUAL TABLE — locked decision from Foundation phase |
| PERS-03 | Stroke points are stored as packed BLOB data for efficient I/O | `sqlite3_bind_blob` / `sqlite3_column_blob` with `withUnsafeBytes` on Swift `Data` |
| PERS-04 | Strokes load on demand per viewport when navigating the canvas | R-tree overlap query on viewport AABB; load triggers on camera pan/zoom delta exceeding threshold |
| PERF-01 | Spatial index (R-tree) enables viewport culling — only visible strokes are processed | In-memory R-tree mirrors database R-tree; culling in Coordinator before mesh rebuild |
| PERF-02 | Strokes whose screen-projected bounding box < 1px are culled | Compute bounding box in screen space after camera transform; discard if width*height < 1 |
| PERF-03 | Level-of-detail simplification renders simplified strokes at low zoom levels | Ramer-Douglas-Peucker on stored canvas-space points with epsilon = 1.0 / zoom |
| PERF-04 | Tile-based memory management with LRU cache keeps memory bounded | Custom LRU (doubly-linked list + dictionary) keyed by tile ID; evict least-recently-used tiles |
| TOOL-03 | User can undo the last stroke with two-finger tap gesture | `UITapGestureRecognizer(numberOfTouchesRequired: 2)` on `CanvasTouchView` |
| TOOL-04 | User can redo with three-finger tap gesture | `UITapGestureRecognizer(numberOfTouchesRequired: 3)` + `editingInteractionConfiguration: .none` to suppress system gesture |
| UX-02 | Drawing preserved across app launches (kill and relaunch restores canvas) | On launch, query ALL strokes from SQLite; reconstruct offscreen texture in one pass |
</phase_requirements>

---

## Summary

Phase 4 adds four interconnected capabilities to the infinite canvas: a SQLite persistence layer (using the R*Tree virtual table already decided in the Foundation phase), viewport-driven spatial culling, LOD simplification for low-zoom rendering, and stroke-by-stroke undo/redo via multi-finger tap gestures.

The persistence layer is the architectural backbone: every completed stroke is written to a two-table SQLite schema (a main `strokes` table with BLOB points, and an `rtree_i32` virtual table for bounding-box queries) on a dedicated background actor. On launch, the full stroke list is fetched and replayed into the offscreen accumulation texture — this is what satisfies UX-02. Viewport loading (PERS-04) extends this: as the user pans, the Coordinator queries the R-tree for strokes newly entering the viewport and issues incremental draw calls to the offscreen texture.

Performance at scale is addressed by three layered mechanisms: (1) spatial culling discards strokes entirely outside the viewport before any mesh work happens, (2) LOD simplification reduces point counts for distant strokes using Ramer-Douglas-Peucker with an epsilon proportional to 1/zoom, and (3) an LRU tile cache bounds resident memory by evicting old tiles from the in-memory stroke list when the canvas exceeds a configured tile budget.

Undo/redo is deliberately simple: a Swift-native stack of committed `[StrokePoint]` arrays (not `UndoManager`, which is designed for text-editing integration). Two-finger tap pops the last stroke; three-finger tap re-pushes it. The offscreen texture is rebuilt from scratch on undo/redo — acceptable for MVP given the offscreen-texture architecture already in place.

**Primary recommendation:** Build in this dependency order — schema + persistence actor first, launch restore second, undo/redo third, culling/LOD/LRU last. Each layer independently testable.

---

## Standard Stack

### Core

| Library | Version | Purpose | Why Standard |
|---------|---------|---------|--------------|
| `libsqlite3` (system) | SQLite 3.x (bundled with iOS) | Relational storage + R*Tree spatial index | Zero dependency; already decided in Foundation; R*Tree built-in |
| `simd` (system) | — | Bounding-box math | Already used throughout the project |
| `Foundation` (system) | — | `Data`, `DispatchQueue`, Swift actors | Already used throughout |

### Supporting

| Library | Version | Purpose | When to Use |
|---------|---------|---------|-------------|
| Swift Actor (`DatabaseActor`) | Swift 5.9+ | Serialize SQLite access on background executor | Use instead of `DispatchQueue` for new code; actors prevent data races statically |
| `NSCache` | — | Fallback tile cache if custom LRU is over-scoped | Only if custom LRU proves unnecessary; NSCache eviction is unpredictable |

### Alternatives Considered

| Instead of | Could Use | Tradeoff |
|------------|-----------|----------|
| Raw SQLite C API | GRDB.swift | GRDB is excellent but adds an external dependency; project constraint is zero deps |
| Raw SQLite C API | SQLite.swift | Same — external dependency; not worth it for one file of schema |
| Custom LRU cache | NSCache | NSCache eviction policy is undefined and not LRU; causes cache thrashing with spatial access patterns |
| Simple undo stack | `UndoManager` | UndoManager is designed for text-editing; adds unnecessary complexity for stroke-array undo |

**Installation:** No new packages. All APIs are system frameworks.

---

## Architecture Patterns

### Recommended Project Structure

```
InfiniteCanvas/
├── Persistence/
│   ├── StrokeDatabase.swift    # SQLite schema, CRUD, R-tree queries (DatabaseActor)
│   └── StrokeRecord.swift      # Value type: id, bounding box, BLOB points
├── Performance/
│   ├── SpatialIndex.swift      # In-memory R-tree mirror for culling (simple AABB array for MVP)
│   ├── StrokeLOD.swift         # Ramer-Douglas-Peucker simplification
│   └── TileCache.swift         # LRU cache keyed by TileID (struct with x, y, z)
└── (existing files unchanged)
```

### Pattern 1: Two-Table SQLite Schema

**What:** A main `strokes` table holds metadata + BLOB points. An `rtree_i32` shadow table provides O(log n) bounding-box queries. The two tables are linked by rowid.

**When to use:** Always. This is the locked architecture from the Foundation phase decision.

**Locked decision from STATE.md:** "SQLite R-tree must use `rtree_i32` (scaled integers) not standard rtree — Float32 precision causes incorrect culling at extreme canvas positions."

```sql
-- Main stroke table
CREATE TABLE IF NOT EXISTS strokes (
    id       INTEGER PRIMARY KEY AUTOINCREMENT,
    is_eraser INTEGER NOT NULL DEFAULT 0,
    points_blob BLOB NOT NULL   -- packed binary: N * (x: Double, y: Double, pressure: Float, width: Float)
);

-- R*Tree spatial index (integer coordinates — scaled from Double world space)
-- Scaling factor: multiply world Double by 1_000 then cast to Int32
-- This gives sub-millimeter precision across a canvas of ~2 million world units
CREATE VIRTUAL TABLE IF NOT EXISTS strokes_rtree USING rtree_i32(
    id,         -- matches strokes.id
    min_x, max_x,
    min_y, max_y
);
```

**Coordinate scaling for rtree_i32:** World coordinates are Double. Scale by 1,000 and clamp to Int32 range before inserting into the R-tree. This gives 0.001-unit precision and supports a canvas radius of ~2,147,483 world units (sufficient for any practical infinite canvas session).

```swift
// Source: SQLite R*Tree documentation + Foundation phase decision
private let rtreeScale: Double = 1_000.0

func scaledInt(_ v: Double) -> Int32 {
    Int32(clamping: Int64(v * rtreeScale))
}
```

**Viewport query:**
```sql
SELECT s.id, s.is_eraser, s.points_blob
FROM strokes s
JOIN strokes_rtree r ON s.id = r.id
WHERE r.min_x <= :maxX AND r.max_x >= :minX
  AND r.min_y <= :maxY AND r.max_y >= :minY;
```

### Pattern 2: BLOB Point Encoding

**What:** Stroke points are packed as raw binary data — no JSON, no CSV. Each point is a fixed-size struct: `(x: Double, y: Double, pressure: Float)` = 20 bytes.

**When to use:** Always for stroke points. JSON encoding would be 5-10x larger and CPU-expensive.

```swift
// Encoding: Swift Data from [StrokePoint]
func encodePoints(_ points: [StrokePoint]) -> Data {
    var data = Data(capacity: points.count * 20)
    for p in points {
        withUnsafeBytes(of: p.x)        { data.append(contentsOf: $0) }  // 8 bytes
        withUnsafeBytes(of: p.y)        { data.append(contentsOf: $0) }  // 8 bytes
        withUnsafeBytes(of: p.pressure) { data.append(contentsOf: $0) }  // 4 bytes
    }
    return data
}

// Decoding: [StrokePoint] from Data
func decodePoints(_ data: Data) -> [(x: Double, y: Double, pressure: Float)] {
    let stride = 20
    guard data.count % stride == 0 else { return [] }
    return (0..<data.count/stride).map { i in
        let base = i * stride
        let x = data.withUnsafeBytes { $0.load(fromByteOffset: base,     as: Double.self) }
        let y = data.withUnsafeBytes { $0.load(fromByteOffset: base + 8,  as: Double.self) }
        let p = data.withUnsafeBytes { $0.load(fromByteOffset: base + 16, as: Float.self) }
        return (x, y, p)
    }
}
```

Note: `touchType`, `altitude`, `azimuth` are used only during live drawing for width computation; they do not need to be persisted for replay. Persist only `(x, y, pressure)` for minimum BLOB size.

### Pattern 3: DatabaseActor

**What:** All SQLite access (reads and writes) goes through a single Swift actor running on a dedicated `SerialExecutor`. This prevents data races at compile time.

**When to use:** All database calls. Never call SQLite from the main thread or the Metal draw thread.

```swift
// Source: Swift Forums actors+SQLite thread (2021), Swift concurrency docs
actor DatabaseActor {
    private var db: OpaquePointer?

    init(path: String) throws {
        // sqlite3_open, CREATE TABLE, CREATE VIRTUAL TABLE, PRAGMA WAL
    }

    func saveStroke(_ points: [StrokePoint], isEraser: Bool) async throws -> Int64 {
        // INSERT into strokes, INSERT into strokes_rtree
        // Returns the new rowid
    }

    func loadStrokes(in viewport: CGRect) async throws -> [StrokeRecord] {
        // R-tree overlap query
    }

    func deleteStroke(id: Int64) async throws {
        // DELETE FROM strokes WHERE id = ?
        // DELETE FROM strokes_rtree WHERE id = ?
    }
}
```

**WAL mode:** Always enable WAL mode at database open for concurrent read/write without blocking:
```swift
sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil)
```

### Pattern 4: Undo/Redo Stack

**What:** A simple two-array command stack. `undoStack` holds committed `StrokeRecord` values (id + points). `redoStack` holds popped records. Two-finger tap pops from undo, pushes to redo, then rebuilds offscreen texture. Three-finger tap reverses the direction.

**When to use:** Simpler than `UndoManager`. No Foundation undo manager thread/dispatch complexity.

```swift
// In Coordinator or a dedicated UndoRedoStack struct
var undoStack: [Int64] = []   // stroke IDs in commit order
var redoStack: [Int64] = []   // IDs available to redo

func commitStroke(id: Int64) {
    undoStack.append(id)
    redoStack.removeAll()     // new stroke clears redo branch
}

func undo() {
    guard let id = undoStack.popLast() else { return }
    redoStack.append(id)
    rebuildOffscreenTexture()  // replay all remaining undoStack strokes
}

func redo() {
    guard let id = redoStack.popLast() else { return }
    undoStack.append(id)
    rebuildOffscreenTexture()  // replay undoStack including restored stroke
}
```

**Offscreen texture rebuild:** On undo/redo, clear the offscreen texture to the background color then replay every stroke ID currently in `undoStack` in order. This is O(n) in stroke count but acceptable for MVP — the existing two-pass architecture handles it without additional Metal passes.

### Pattern 5: Viewport Culling

**What:** Before rebuilding vertex buffers for the offscreen texture (or checking what needs loading), filter the loaded stroke set to only those whose world-space bounding box overlaps the current viewport AABB.

**When to use:** Every draw call that iterates over the committed stroke list.

```swift
// PERF-01: Viewport AABB culling
func isVisible(stroke: StrokeRecord, camera: Camera, viewportSize: SIMD2<Float>) -> Bool {
    // Compute stroke bounding box in screen space
    let screenMinX = (stroke.minX - camera.x) * camera.z
    let screenMaxX = (stroke.maxX - camera.x) * camera.z
    let screenMinY = (stroke.minY - camera.y) * camera.z
    let screenMaxY = (stroke.maxY - camera.y) * camera.z

    let vw = Double(viewportSize.x)
    let vh = Double(viewportSize.y)

    // PERF-02: Sub-pixel cull
    let screenW = screenMaxX - screenMinX
    let screenH = screenMaxY - screenMinY
    if screenW * screenH < 1.0 { return false }

    // Viewport overlap test
    return screenMaxX >= 0 && screenMinX <= vw
        && screenMaxY >= 0 && screenMinY <= vh
}
```

### Pattern 6: LOD Simplification (Ramer-Douglas-Peucker)

**What:** At low zoom levels, simplify each stroke's point array before mesh generation. Epsilon is chosen to be 1 screen pixel in world-space units: `epsilon = 1.0 / camera.z`.

**When to use:** During mesh generation for each stroke at the current zoom level. Cache simplified results per (strokeID, LOD bucket) to avoid re-running RDP every frame.

**LOD buckets:** Three tiers avoids over-caching:
- Zoom >= 0.5: full resolution (no simplification)
- Zoom [0.1, 0.5): `epsilon = 2.0 / camera.z`
- Zoom < 0.1: `epsilon = 5.0 / camera.z`

```swift
// Pure Swift — no dependencies. O(n log n) average case.
// Source: Ramer-Douglas-Peucker algorithm (Wikipedia, standard CS algorithm)
enum StrokeLOD {
    static func simplify(points: [SIMD2<Double>], epsilon: Double) -> [SIMD2<Double>] {
        guard points.count > 2 else { return points }
        var maxDist = 0.0
        var maxIdx = 0
        let first = points.first!
        let last = points.last!

        for i in 1..<points.count - 1 {
            let d = perpendicularDistance(point: points[i], lineStart: first, lineEnd: last)
            if d > maxDist { maxDist = d; maxIdx = i }
        }

        if maxDist > epsilon {
            let left  = simplify(points: Array(points[0...maxIdx]),   epsilon: epsilon)
            let right = simplify(points: Array(points[maxIdx...]),     epsilon: epsilon)
            return left.dropLast() + right
        } else {
            return [first, last]
        }
    }

    private static func perpendicularDistance(
        point: SIMD2<Double>, lineStart: SIMD2<Double>, lineEnd: SIMD2<Double>
    ) -> Double {
        let dx = lineEnd.x - lineStart.x
        let dy = lineEnd.y - lineStart.y
        let len2 = dx*dx + dy*dy
        guard len2 > 1e-12 else {
            let ex = point.x - lineStart.x
            let ey = point.y - lineStart.y
            return sqrt(ex*ex + ey*ey)
        }
        let num = abs(dy * point.x - dx * point.y + lineEnd.x * lineStart.y - lineEnd.y * lineStart.x)
        return num / sqrt(len2)
    }
}
```

### Pattern 7: LRU Tile Cache

**What:** The canvas is partitioned into square tiles in world space. Each tile key is `(tileX: Int, tileY: Int, zoom: Int)` — zoom quantized to a power of 2 level. The LRU cache tracks which tiles' strokes are resident in memory. When the cache exceeds `maxTiles` (e.g., 64), the least-recently-used tile's strokes are evicted from the in-memory stroke list.

**When to use:** After basic culling and LOD are working; PERF-04 is the lowest priority in phase 4.

```swift
// Source: Standard LRU algorithm — doubly-linked list + dictionary, O(1) access
struct TileID: Hashable {
    let x: Int
    let y: Int
}

final class TileCache {
    private let maxTiles: Int
    private var cache: [TileID: [StrokeRecord]] = [:]
    private var order: [TileID] = []  // front = most recent

    func get(_ key: TileID) -> [StrokeRecord]? {
        guard let val = cache[key] else { return nil }
        touch(key)
        return val
    }

    func set(_ key: TileID, strokes: [StrokeRecord]) {
        cache[key] = strokes
        touch(key)
        while cache.count > maxTiles {
            let lru = order.removeLast()
            cache.removeValue(forKey: lru)
        }
    }

    private func touch(_ key: TileID) {
        order.removeAll { $0 == key }
        order.insert(key, at: 0)
    }
}
```

**Tile size:** 2048 world units (matches a typical screen width at zoom=1). Each tile covers a screen-sized chunk.

### Pattern 8: Undo/Redo Tap Gesture Setup

**What:** Two `UITapGestureRecognizer` instances added to `CanvasTouchView`. The three-finger recognizer requires suppressing the system three-finger undo gesture via `editingInteractionConfiguration`.

```swift
// Added in CanvasMetalView.makeUIView (alongside pan/pinch):

// TOOL-03: Two-finger tap = undo
let undoTap = UITapGestureRecognizer(target: coordinator,
                                     action: #selector(Coordinator.handleUndo))
undoTap.numberOfTouchesRequired = 2
undoTap.numberOfTapsRequired = 1
canvasTouchView.addGestureRecognizer(undoTap)

// TOOL-04: Three-finger tap = redo
let redoTap = UITapGestureRecognizer(target: coordinator,
                                     action: #selector(Coordinator.handleRedo))
redoTap.numberOfTouchesRequired = 3
redoTap.numberOfTapsRequired = 1
canvasTouchView.addGestureRecognizer(redoTap)
```

**System gesture suppression** — override in `CanvasTouchView` (the `MTKView` subclass):
```swift
// CanvasTouchView already is an MTKView subclass — add this override:
override var editingInteractionConfiguration: UIEditingInteractionConfiguration {
    return .none  // Suppresses system three-finger undo/redo/copy/paste gestures
}
```

This override must be on the view that is first responder or in the responder chain above the canvas.

**Conflict with pan gesture:** The two-finger tap and two-finger pan gesture may conflict. Use `requireGestureRecognizerToFail` so that the pan gesture must fail (not begin) before the two-finger tap fires. Taps fire instantaneously; pans need movement, so in practice the conflict is minimal, but the dependency is needed for correct behavior.

```swift
undoTap.require(toFail: panGesture)
```

### Anti-Patterns to Avoid

- **Don't use `UndoManager`** for stroke undo. It's designed for text-editing integration with the responder chain. A simple array stack is 10 lines and zero surprises.
- **Don't use standard `rtree`** — use `rtree_i32`. The Foundation phase decision is explicit: Float32 R-tree precision causes incorrect culling at extreme canvas positions.
- **Don't rebuild the offscreen texture on every camera change.** Only rebuild on undo/redo or on initial launch restore. During normal drawing, strokes accumulate into the texture incrementally.
- **Don't run R-tree queries on the main thread.** The SQLite R-tree query is fast but can block during WAL checkpointing. Always call through `DatabaseActor` from an `async` context.
- **Don't load all strokes on launch and re-run MeshGenerator.** Load all strokes from DB on launch, then replay them into the offscreen texture in a single batch Metal pass — not one draw call per stroke.
- **Don't use `NSCache` for tiles.** NSCache eviction order is not LRU and is not documented. Spatial access patterns will cause NSCache to behave poorly.

---

## Don't Hand-Roll

| Problem | Don't Build | Use Instead | Why |
|---------|-------------|-------------|-----|
| Spatial queries | Manual O(n) loop through all strokes | SQLite `rtree_i32` virtual table | Built into iOS SQLite; O(log n); persistent across launches |
| Thread-safe DB access | Manual `DispatchQueue` + locks | Swift `actor DatabaseActor` | Compiler-enforced safety; no runtime deadlock risk |
| Point array serialization | Custom CSV/JSON format | Raw `Data` with `withUnsafeBytes` | 5-10x smaller; zero parse overhead |
| Polyline simplification | Custom decimation algorithm | Ramer-Douglas-Peucker (hand-implement, it's 30 lines) | Standard algorithm; well-understood epsilon behavior |
| WAL configuration | Retry-based write batching | `PRAGMA journal_mode=WAL` | SQLite built-in; one line |

**Key insight:** SQLite on iOS is a mature, high-performance embedded database. The R-tree extension, WAL mode, and BLOB storage handle the hard problems. The application layer just needs correct schema design and actor-based threading.

---

## Common Pitfalls

### Pitfall 1: Using `rtree` instead of `rtree_i32`
**What goes wrong:** Float32 coordinates in the standard R-tree lose precision at extreme canvas positions (large Double world coordinates, e.g., after panning 100,000 world units). Strokes near those positions are missed by viewport queries or incorrectly included.
**Why it happens:** The standard `rtree` stores min/max as Float32. Double world coordinates truncated to Float32 introduce errors up to ~1 world unit at large offsets.
**How to avoid:** Always use `rtree_i32` with integer scaling (multiply by 1,000 before casting to Int32).
**Warning signs:** Strokes appearing/disappearing at extreme pan distances.

### Pitfall 2: Three-Finger Gesture Conflicts with iOS System Gestures
**What goes wrong:** iOS 13+ has a built-in three-finger undo/redo/copy/paste gesture. Your three-finger tap for redo will conflict with it, causing an iOS-level undo/redo badge to appear.
**Why it happens:** The system gesture is handled at the application level, above UIKit gesture recognizers.
**How to avoid:** Override `editingInteractionConfiguration` to return `.none` on the view or view controller in the responder chain.
**Warning signs:** iOS undo badge appearing when tapping with three fingers; custom redo handler fires unreliably.

### Pitfall 3: Two-Finger Tap Firing During Pan Gesture Start
**What goes wrong:** A two-finger pan that starts slowly fires the two-finger tap undo recognizer before the pan recognizer takes over, causing accidental undos during navigation.
**Why it happens:** Tap recognizers fire quickly; the pan recognizer needs a minimum distance before it enters the `.began` state.
**How to avoid:** `undoTap.require(toFail: panGesture)` — the tap won't fire if the pan recognizer begins.
**Warning signs:** Accidental undo when starting a slow two-finger pan.

### Pitfall 4: Rebuilding Offscreen Texture with One Draw Call Per Stroke (Slow)
**What goes wrong:** On launch restore or undo/redo, iterating over all strokes and issuing one `commitStroke()` per stroke through the existing Renderer API — which submits one Metal command buffer per stroke — is O(n) command buffer submissions.
**Why it happens:** The current `Renderer.commitStroke()` is designed for real-time single-stroke commits.
**How to avoid:** Add a batch draw path: encode all restore strokes into a single command buffer with multiple draw calls (one per stroke), not one command buffer per stroke. Or: clear offscreen texture and run a single render pass with all stroke meshes.
**Warning signs:** Launch restore takes 2+ seconds for 500+ strokes.

### Pitfall 5: Running SQLite Writes on the Metal Draw Thread
**What goes wrong:** `draw(in:)` is called on the Metal thread. Blocking it with SQLite I/O causes frame drops and potentially missed 60fps deadlines.
**Why it happens:** The current Coordinator calls `consumeCompletedStroke()` inside `draw(in:)` — it's tempting to add `database.saveStroke(...)` there.
**How to avoid:** After consuming the completed stroke, dispatch the save to `DatabaseActor` with `Task { await database.saveStroke(...) }` — fire-and-forget, does not block the draw thread.
**Warning signs:** Frame time spikes to >16ms coinciding with stroke completion.

### Pitfall 6: Forgetting to Delete from Both `strokes` AND `strokes_rtree` on Undo
**What goes wrong:** Undo deletes from `strokes` but leaves the bounding box in `strokes_rtree`. The deleted stroke never appears visually, but its bounding box remains in spatial queries — causing phantom culling behavior or incorrect viewport loads.
**Why it happens:** R-tree is a separate virtual table; SQLite does not automatically cascade deletes to it.
**How to avoid:** Always delete from both tables in a transaction. Or use a SQLite trigger (though triggers add hidden complexity — prefer explicit deletes).

### Pitfall 7: LOD Epsilon in Screen Space vs World Space
**What goes wrong:** Using a fixed epsilon in screen-pixel space instead of world-space causes over-simplification when zoomed in (strokes become jagged at high zoom).
**Why it happens:** RDP epsilon is a distance in the coordinate space of the input points. If points are in world space, epsilon must also be in world space.
**How to avoid:** Compute `epsilon = 1.0 / camera.z` to get "1 screen pixel" in world-space units. This ensures strokes are only simplified when their fine detail would be sub-pixel anyway.

---

## Code Examples

### SQLite Database Open with WAL Mode

```swift
// Source: SQLite official documentation (sqlite.org)
func openDatabase(at path: String) throws -> OpaquePointer {
    var db: OpaquePointer?
    guard sqlite3_open(path, &db) == SQLITE_OK, let db else {
        throw DatabaseError.openFailed
    }
    sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil)
    sqlite3_exec(db, "PRAGMA synchronous=NORMAL;", nil, nil, nil)  // safe with WAL
    return db
}
```

### R-tree Viewport Query

```swift
// Source: sqlite.org/rtree.html overlap query pattern
// Viewport: minX/maxX/minY/maxY are scaled Int32 values
let sql = """
    SELECT s.id, s.is_eraser, s.points_blob
    FROM strokes s
    JOIN strokes_rtree r ON s.id = r.id
    WHERE r.min_x <= ? AND r.max_x >= ?
      AND r.min_y <= ? AND r.max_y >= ?
    """
// Bind order: maxX, minX, maxY, minY (matches WHERE clause)
```

### Launch Restore (Replay All Strokes into Offscreen Texture)

```swift
// Called once after Renderer is initialized, before first draw
// Run on a background Task, then dispatch result to main queue
func restoreCanvas() async {
    let allStrokes = try await database.loadAllStrokes()
    // Build all meshes off main thread
    let meshes: [(vertices: [StrokeVertex], isEraser: Bool)] = allStrokes.map { record in
        let points = decode(record.blob)
        let positions = points.map { SIMD2<Double>($0.x, $0.y) }
        let smoothed = CurveFitter.catmullRomSpline(points: positions)
        // ... width interpolation ...
        let vertices = MeshGenerator.buildMesh(points: smoothed, widths: ..., camera: camera, color: ...)
        return (vertices, record.isEraser)
    }
    // Submit all meshes in a single batch Metal pass on main thread
    await MainActor.run {
        renderer.batchCommit(meshes)
    }
}
```

---

## State of the Art

| Old Approach | Current Approach | When Changed | Impact |
|--------------|------------------|--------------|--------|
| `DispatchQueue` + manual locking for DB | Swift `actor` for DB isolation | Swift 5.5 (iOS 15) | Compiler-enforced safety, less boilerplate |
| NSCache for spatial tile eviction | Custom LRU or deterministic cache | Ongoing | NSCache eviction is non-deterministic; custom LRU is 40 lines and predictable |
| `UndoManager` for drawing undo | Simple array stack | Always for drawing apps | UndoManager designed for document/text; array stack is simpler for atomic stroke undo |
| `PRAGMA synchronous=FULL` | `PRAGMA synchronous=NORMAL` with WAL | SQLite 3.x | WAL mode makes NORMAL safe; significant write throughput improvement |

**Deprecated/outdated:**
- Standard `rtree` for this project: Ruled out in Foundation phase due to Float32 precision. Use `rtree_i32` exclusively.
- Rebuilding offscreen texture with one command buffer per stroke: Use batch draw path for launch restore and undo/redo.

---

## Open Questions

1. **Batch offscreen texture rebuild API**
   - What we know: Current `Renderer.commitStroke()` submits one command buffer per stroke.
   - What's unclear: Whether a `batchCommit([])` method should encode all meshes in one render pass or in multiple draw calls within one command buffer.
   - Recommendation: Multiple draw calls within one command buffer. The encoder handles ordering; one command buffer submission overhead vs. n overhead. Measure on device if 1,000+ strokes show latency.

2. **Viewport change threshold for incremental DB load (PERS-04)**
   - What we know: The camera fires pan/zoom events on every gesture frame (continuous rendering).
   - What's unclear: How large a viewport delta should trigger a new R-tree query. Too frequent = DB contention; too infrequent = strokes pop in.
   - Recommendation: Query when viewport center moves > 25% of viewport size, or zoom changes by >20%. Debounce with 100ms minimum between queries.

3. **Undo of eraser strokes**
   - What we know: Eraser strokes are committed via the eraser blend pipeline. Undoing an eraser means re-drawing all non-erased strokes without the eraser — which is covered by the "replay all undoStack IDs" approach.
   - What's unclear: Whether re-running the eraser pipeline produces identical results to the original (alpha accumulation may differ slightly if order changes).
   - Recommendation: Replay all strokes in undoStack order, including eraser strokes, in the rebuild pass. The accumulation texture clears to transparent before replay, so ordering is deterministic.

---

## Validation Architecture

### Test Framework

| Property | Value |
|----------|-------|
| Framework | XCTest (existing, confirmed in InfiniteCanvasTests/) |
| Config file | InfiniteCanvas.xcodeproj (Xcode scheme) |
| Quick run command | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro (12.9-inch)' -only-testing:InfiniteCanvasTests` |
| Full suite command | Same (all tests in InfiniteCanvasTests/) |

### Phase Requirements → Test Map

| Req ID | Behavior | Test Type | Automated Command | File Exists? |
|--------|----------|-----------|-------------------|-------------|
| PERS-01 | Stroke saved to DB on completion | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PersistenceTests/testStrokeSavedAfterCompletion` | Wave 0 |
| PERS-02 | R-tree spatial query returns overlapping strokes | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PersistenceTests/testRTreeViewportQuery` | Wave 0 |
| PERS-03 | BLOB encode/decode round-trips correctly | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PersistenceTests/testBlobRoundTrip` | Wave 0 |
| PERS-04 | Viewport pan loads new strokes from DB | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PersistenceTests/testViewportLoadOnPan` | Wave 0 |
| PERF-01 | Off-viewport strokes culled before mesh build | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PerformanceTests/testViewportCulling` | Wave 0 |
| PERF-02 | Sub-pixel strokes culled | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PerformanceTests/testSubPixelCull` | Wave 0 |
| PERF-03 | RDP simplification reduces point count at low zoom | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PerformanceTests/testLODSimplification` | Wave 0 |
| PERF-04 | LRU evicts oldest tile when capacity exceeded | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PerformanceTests/testLRUEviction` | Wave 0 |
| TOOL-03 | Undo pops last stroke from stack | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/UndoRedoTests/testUndoPopsLastStroke` | Wave 0 |
| TOOL-04 | Redo re-pushes last undone stroke | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/UndoRedoTests/testRedoRestoresStroke` | Wave 0 |
| UX-02 | Canvas restored after simulated re-launch | integration | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PersistenceTests/testCanvasRestoreOnLaunch` | Wave 0 |

### Sampling Rate

- **Per task commit:** `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro (12.9-inch) (6th generation)' -only-testing:InfiniteCanvasTests/PersistenceTests -only-testing:InfiniteCanvasTests/PerformanceTests -only-testing:InfiniteCanvasTests/UndoRedoTests`
- **Per wave merge:** Full suite (all InfiniteCanvasTests)
- **Phase gate:** Full suite green before `/gsd:verify-work`

### Wave 0 Gaps

- [ ] `InfiniteCanvasTests/PersistenceTests.swift` — covers PERS-01, PERS-02, PERS-03, PERS-04, UX-02
- [ ] `InfiniteCanvasTests/PerformanceTests.swift` — covers PERF-01, PERF-02, PERF-03, PERF-04
- [ ] `InfiniteCanvasTests/UndoRedoTests.swift` — covers TOOL-03, TOOL-04
- [ ] `InfiniteCanvas/Persistence/StrokeDatabase.swift` — must exist before any persistence test
- [ ] `InfiniteCanvas/Performance/StrokeLOD.swift` — pure Swift, testable without GPU

All three test files need to be created in Wave 0. The pure-Swift components (`StrokeLOD`, BLOB encode/decode, LRU cache, undo stack) are fully testable without a simulator. `StrokeDatabase` tests will use an in-memory SQLite database (`:memory:` path) to avoid file system setup.

---

## Sources

### Primary (HIGH confidence)
- [sqlite.org/rtree.html](https://www.sqlite.org/rtree.html) — R*Tree module: `rtree_i32` syntax, bounding box query patterns, coordinate rounding behavior
- Foundation phase decisions in `STATE.md` — `rtree_i32` (not standard rtree), zero external dependencies, SQLite as the persistence layer
- Existing Swift source files — confirmed APIs, architecture patterns, and type signatures already in use

### Secondary (MEDIUM confidence)
- [hackingwithswift.com — editingInteractionConfiguration](https://www.hackingwithswift.com/example-code/uikit/how-to-disable-undo-redo-copy-and-paste-gestures-using-editinginteractionconfiguration) — verified override pattern for suppressing three-finger system gesture
- [Apple Developer Forums — three-finger gesture bug (iOS 16)](https://developer.apple.com/forums/thread/714425) — confirms system gesture conflict is real and `editingInteractionConfiguration = .none` is the fix
- [antv.vision infinite canvas tutorial lesson 8](https://antv.vision/infinite-canvas-tutorial/guide/lesson-008) — R-tree culling achieving 33x query speedup; bounding box viewport query pattern
- [Swift Forums — actors + SQLite](https://forums.swift.org/t/actors-threading-and-sqlite/49710) — actor-based SQLite isolation pattern
- [mohit-bhalla.medium.com — WAL mode](https://mohit-bhalla.medium.com/understanding-wal-mode-in-sqlite-boosting-performance-in-sql-crud-operations-for-ios-5a8bd8be93d2) — WAL mode concurrency behavior on iOS
- [Wikipedia — Ramer-Douglas-Peucker](https://en.wikipedia.org/wiki/Ramer%E2%80%93Douglas%E2%80%93Peucker_algorithm) — algorithm correctness and epsilon semantics

### Tertiary (LOW confidence)
- [nicklockwood/LRUCache](https://github.com/nicklockwood/LRUCache) — confirms NSCache eviction is non-deterministic; LRU implementation reference (not used as dependency — hand-implement)

---

## Metadata

**Confidence breakdown:**
- Standard stack: HIGH — all system frameworks, zero new dependencies, confirmed by project constraints
- Schema design: HIGH — rtree_i32 was a locked Foundation decision; R-tree SQL patterns verified from sqlite.org
- Architecture: HIGH — all patterns consistent with existing codebase (actor threading, pure-Swift model types, UIKit gesture setup)
- Pitfalls: HIGH — rtree_i32 decision explicitly called out in STATE.md; three-finger gesture conflict confirmed in Apple forums; remaining pitfalls follow from the existing architecture
- LOD: MEDIUM — RDP algorithm is well-established; epsilon-per-zoom formula is standard but the specific LOD bucket thresholds (0.1, 0.5) are heuristic and should be tuned on device
- LRU tile size/count: LOW — tile size (2048 world units) and max tiles (64) are starting points; actual memory behavior depends on stroke density and geometry complexity

**Research date:** 2026-03-15
**Valid until:** 2026-06-15 (stable APIs — SQLite, UIKit gestures, Swift actors are all stable)
