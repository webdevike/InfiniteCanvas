import SwiftUI
import MetalKit

/// UIViewRepresentable bridging SwiftUI to CanvasTouchView (MTKView subclass)
/// with gesture recognizers and input handling.
///
/// The Coordinator owns the Camera directly (NOT via SwiftUI @Binding) to avoid
/// SwiftUI state churn on the hot gesture path (research pitfall #4).
struct CanvasMetalView: UIViewRepresentable {

    /// Tool selection state — drives pen vs eraser pipeline selection.
    let toolState: ToolState

    func makeCoordinator() -> Coordinator {
        Coordinator(toolState: toolState)
    }

    func makeUIView(context: Context) -> CanvasTouchView {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal is not supported on this device")
        }

        let canvasTouchView = CanvasTouchView(frame: .zero, device: device)

        // LOCKED: on-demand rendering
        canvasTouchView.isPaused = false          // continuous rendering for stroke animation
        canvasTouchView.enableSetNeedsDisplay = false

        // LOCKED: pixel format
        canvasTouchView.colorPixelFormat = .bgra8Unorm

        // LOCKED: off-white clear color
        canvasTouchView.clearColor = MTLClearColor(red: 0.98, green: 0.98, blue: 0.97, alpha: 1.0)

        // CRITICAL: enable multi-touch delivery to touches* methods
        // UIView defaults to false which blocks multi-touch events entirely.
        canvasTouchView.isMultipleTouchEnabled = true

        // Set up renderer and delegate
        let coordinator = context.coordinator
        do {
            let renderer = try Renderer(device: device)
            coordinator.renderer = renderer
        } catch {
            fatalError("Failed to create Renderer: \(error)")
        }
        coordinator.mtkView = canvasTouchView
        canvasTouchView.delegate = coordinator

        // Wire InputHandler: sync camera and attach to view
        coordinator.inputHandler.camera = coordinator.camera
        canvasTouchView.inputHandler = coordinator.inputHandler

        // LOCKED: Pan gesture — two-finger, direct touch only (Pencil draws in Phase 2)
        let panGesture = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePan(_:)))
        panGesture.minimumNumberOfTouches = 2
        panGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        panGesture.delegate = coordinator
        canvasTouchView.addGestureRecognizer(panGesture)

        // LOCKED: Pinch gesture — direct touch only
        let pinchGesture = UIPinchGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinchGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pinchGesture.delegate = coordinator
        canvasTouchView.addGestureRecognizer(pinchGesture)

        // Undo: two-finger tap. Must fail pan gesture to avoid accidental undo during slow pan.
        let undoTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleUndo))
        undoTap.numberOfTouchesRequired = 2
        undoTap.numberOfTapsRequired = 1
        undoTap.require(toFail: panGesture)
        canvasTouchView.addGestureRecognizer(undoTap)

        // Redo: three-finger tap.
        let redoTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleRedo))
        redoTap.numberOfTouchesRequired = 3
        redoTap.numberOfTapsRequired = 1
        canvasTouchView.addGestureRecognizer(redoTap)

        // Initialize persistence: open SQLite database and restore canvas state.
        let dbPath = FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("canvas.sqlite3")
            .path
        coordinator.database = try? StrokeDatabase(path: dbPath)

        // Restore persisted strokes after renderer is set up.
        coordinator.restoreCanvas()

        return canvasTouchView
    }

    func updateUIView(_ uiView: CanvasTouchView, context: Context) {
        // Only trigger re-render if explicitly needed.
        // Camera mutations happen directly in the Coordinator via gestures,
        // so we avoid spurious renders from SwiftUI state changes.
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, MTKViewDelegate, UIGestureRecognizerDelegate {

        /// Camera owned directly by Coordinator — NOT via SwiftUI @Binding for hot path performance.
        var camera: Camera = Camera(x: 0, y: 0, z: 1.0)

        /// The Metal renderer.
        var renderer: Renderer!

        /// The input handler for touch-to-stroke conversion.
        let inputHandler = InputHandler(camera: Camera(x: 0, y: 0, z: 1.0))

        /// Tool selection state for pen/eraser pipeline selection.
        let toolState: ToolState

        /// Weak reference to the CanvasTouchView for triggering on-demand renders.
        weak var mtkView: CanvasTouchView?

        // MARK: - Persistence

        /// SQLite database for persisting strokes across launches.
        var database: StrokeDatabase?

        /// Two-array undo/redo tracker keyed by database row IDs.
        var undoRedoStack = UndoRedoStack()

        /// In-memory cache of all active stroke records loaded from DB.
        ///
        /// Used as the source of truth for offscreen texture rebuild.
        /// Keyed by stroke ID for O(1) lookup during undo/redo filtering.
        var allStrokeRecords: [Int64: StrokeRecord] = [:]

        /// In-memory cache of all active stroke points — used for re-meshing during undo/redo.
        ///
        /// Keyed by stroke ID, value is (points, isEraser) needed for re-meshing.
        /// On undo, data moves from here to `redoCache`. On new commit, `redoCache` is cleared.
        var strokeCache: [Int64: (points: [StrokePoint], isEraser: Bool)] = [:]

        /// Cache for strokes that have been undone, enabling redo to re-save them.
        ///
        /// Cleared whenever a new stroke is committed (matches redoStack clearing behavior).
        var redoCache: [Int64: (points: [StrokePoint], isEraser: Bool)] = [:]

        // MARK: - Performance: Tile Cache + Viewport Tracking

        /// LRU tile cache for stroke records grouped by 2048-world-unit tiles (PERF-04).
        var tileCache = TileCache<[StrokeRecord]>(maxTiles: 64)

        /// Viewport center at the last DB query (world space x/y).
        private var lastViewportCenter: SIMD2<Double> = .zero

        /// Zoom level at the last DB query.
        private var lastViewportZoom: Double = 1.0

        /// Threshold fraction of viewport dimension for re-querying DB (25%).
        private let viewportQueryThreshold: Double = 0.25

        /// Timestamp of last viewport DB query (seconds since reference date).
        private var lastQueryTime: TimeInterval = 0

        /// Minimum interval between viewport DB queries (100 ms).
        private let queryDebounceInterval: TimeInterval = 0.1

        init(toolState: ToolState) {
            self.toolState = toolState
        }

        // MARK: - Gesture Handlers

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let delta = gesture.translation(in: view)
            camera = camera.applyPan(dx: Double(delta.x), dy: Double(delta.y))
            gesture.setTranslation(.zero, in: view) // Incremental deltas
            renderer.camera = camera
            // Keep InputHandler camera in sync for accurate coordinate conversion
            inputHandler.camera = camera
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let view = gesture.view else { return }
            let pinchCenter = gesture.location(in: view)
            camera = camera.applyZoom(scale: Double(gesture.scale), center: pinchCenter)
            gesture.scale = 1.0 // Reset for incremental scale
            renderer.camera = camera
            // Keep InputHandler camera in sync for accurate coordinate conversion
            inputHandler.camera = camera
        }

        // MARK: - Undo / Redo

        @objc func handleUndo() {
            guard let id = undoRedoStack.undo() else { return }

            // Move stroke data to redo cache before clearing from active cache
            if let data = strokeCache.removeValue(forKey: id) {
                redoCache[id] = data
            }

            // Remove from allStrokeRecords
            let removedRecord = allStrokeRecords.removeValue(forKey: id)
            _ = removedRecord // used below for redo cache if needed

            // Delete from database (fire-and-forget)
            Task { [weak self] in
                guard let db = self?.database else { return }
                try? await db.deleteStroke(id: id)
            }

            // Rebuild from remaining active records in undo order
            let activeIDs = undoRedoStack.allActiveIDs
            let activeRecords = activeIDs.compactMap { allStrokeRecords[$0] }
            rebuildOffscreenTexture(from: activeRecords)
        }

        @objc func handleRedo() {
            guard let id = undoRedoStack.redo() else { return }
            guard let cached = redoCache[id] else { return }

            // Move stroke data back to active cache
            strokeCache[id] = cached

            // Re-save to database using a new ID. The old ID is stale after deletion.
            // We re-commit using new DB ID and update the stack.
            Task { [weak self] in
                guard let self = self, let db = self.database else { return }
                do {
                    let newId = try await db.saveStroke(points: cached.points, isEraser: cached.isEraser)
                    await MainActor.run {
                        // Replace old stale ID in stack with new DB ID
                        self.strokeCache.removeValue(forKey: id)
                        self.redoCache.removeValue(forKey: id)
                        // Pop the redo-restored id and replace with newId
                        // (redo() already pushed id onto undoStack — swap it out)
                        self.undoRedoStack.replaceID(old: id, new: newId)
                        self.strokeCache[newId] = cached

                        // Build a temporary StrokeRecord for the redo'd stroke
                        // (bounding box computed from cached points)
                        var minX = cached.points.first?.x ?? 0
                        var maxX = cached.points.first?.x ?? 0
                        var minY = cached.points.first?.y ?? 0
                        var maxY = cached.points.first?.y ?? 0
                        for p in cached.points {
                            if p.x < minX { minX = p.x }
                            if p.x > maxX { maxX = p.x }
                            if p.y < minY { minY = p.y }
                            if p.y > maxY { maxY = p.y }
                        }
                        let newRecord = StrokeRecord(
                            id: newId,
                            isEraser: cached.isEraser,
                            pointsBlob: encodePoints(cached.points),
                            minX: minX, maxX: maxX,
                            minY: minY, maxY: maxY
                        )
                        self.allStrokeRecords[newId] = newRecord

                        let activeIDs = self.undoRedoStack.allActiveIDs
                        let activeRecords = activeIDs.compactMap { self.allStrokeRecords[$0] }
                        self.rebuildOffscreenTexture(from: activeRecords)
                    }
                } catch {
                    // If re-save fails, revert the undo stack entry
                    await MainActor.run {
                        _ = self.undoRedoStack.undo()
                        self.strokeCache.removeValue(forKey: id)
                    }
                }
            }
        }

        // MARK: - Canvas Restore

        /// Restores all persisted strokes from the database on app launch.
        ///
        /// Called once after the renderer is ready (in `makeUIView`).
        /// Decodes each stroke's BLOB, populates in-memory caches, and calls
        /// `rebuildOffscreenTexture` to populate the offscreen texture.
        func restoreCanvas() {
            Task { [weak self] in
                guard let self = self, let db = self.database else { return }
                do {
                    let records = try await db.loadAllStrokes()
                    await MainActor.run {
                        // Rebuild in-memory caches
                        self.undoRedoStack = UndoRedoStack()
                        self.strokeCache.removeAll()
                        self.allStrokeRecords.removeAll()

                        for record in records {
                            let rawPoints = decodePoints(record.pointsBlob)
                            let strokePoints = rawPoints.map { raw in
                                StrokePoint(x: raw.x, y: raw.y, timestamp: 0,
                                            pressure: raw.pressure, touchType: .finger,
                                            altitude: .pi / 2, azimuth: 0)
                            }
                            self.strokeCache[record.id] = (points: strokePoints, isEraser: record.isEraser)
                            self.allStrokeRecords[record.id] = record
                            self.undoRedoStack.commitStroke(id: record.id)
                        }
                        self.rebuildOffscreenTexture(from: records)
                    }
                } catch {
                    // Non-fatal: canvas starts empty if DB load fails
                }
            }
        }

        // MARK: - Offscreen Texture Rebuild

        /// Rebuilds the offscreen texture from the given stroke records with culling and LOD.
        ///
        /// Applies two performance layers:
        /// 1. `ViewportCuller.isVisible` — skips strokes whose AABBs are outside the viewport.
        /// 2. `StrokeLOD.simplify` — reduces point counts at low zoom levels.
        /// 3. `TileCache` — groups visible strokes by 2048-unit tile for fast re-use (PERF-04).
        ///
        /// Called after undo, redo, restore, or viewport-driven incremental load.
        /// Does NOT block the draw thread — all callers are on MainActor.
        func rebuildOffscreenTexture(from records: [StrokeRecord]) {
            let vpSize = viewportSize()
            let zoom = camera.z
            let lodBucket = StrokeLOD.bucket(zoom: zoom)
            let epsilon = StrokeLOD.epsilon(for: lodBucket, zoom: zoom)

            // Group visible records by tile (PERF-04)
            var tileGroups: [TileID: [StrokeRecord]] = [:]
            var visibleRecords: [StrokeRecord] = []

            for record in records {
                // Viewport culling (PERF-01, PERF-02)
                guard ViewportCuller.isVisible(
                    strokeMinX: record.minX, strokeMaxX: record.maxX,
                    strokeMinY: record.minY, strokeMaxY: record.maxY,
                    camera: camera, viewportSize: vpSize
                ) else { continue }

                visibleRecords.append(record)

                // Group by tile for cache population
                let tileX = Int(floor(record.minX / 2048))
                let tileY = Int(floor(record.minY / 2048))
                let tileID = TileID(x: tileX, y: tileY)
                tileGroups[tileID, default: []].append(record)
            }

            // Populate tile cache with visible groups (LRU eviction handles memory bounds)
            for (tileID, group) in tileGroups {
                tileCache.set(tileID, value: group)
            }

            // Build meshes from visible records with LOD simplification (PERF-03)
            var meshes: [(vertices: [StrokeVertex], isEraser: Bool)] = []

            for record in visibleRecords {
                let rawPoints = decodePoints(record.pointsBlob)
                guard rawPoints.count >= 2 else { continue }

                var positions = rawPoints.map { SIMD2<Double>($0.x, $0.y) }

                // Apply LOD simplification before mesh generation (PERF-03)
                if lodBucket != .full {
                    positions = StrokeLOD.simplify(points: positions, epsilon: epsilon)
                    guard positions.count >= 2 else { continue }
                }

                // Reconstruct StrokePoints for width calculation
                let strokePoints = rawPoints.map { raw in
                    StrokePoint(x: raw.x, y: raw.y, timestamp: 0,
                                pressure: raw.pressure, touchType: .finger,
                                altitude: .pi / 2, azimuth: 0)
                }

                // Use cached points for width if available, else reconstruct
                let cachedData = strokeCache[record.id]
                let pointsForWidth = cachedData?.points ?? strokePoints

                let widths = (0..<pointsForWidth.count).map {
                    CurveFitter.strokeWidth(at: $0, points: pointsForWidth)
                }
                let smoothed = CurveFitter.catmullRomSpline(points: positions)
                let smoothedWidths = interpolateWidths(
                    original: widths,
                    originalCount: pointsForWidth.count,
                    smoothedCount: smoothed.count
                )
                let color = SIMD4<Float>(0.1, 0.1, 0.1, 1.0)
                let vertices = MeshGenerator.buildMesh(
                    points: smoothed,
                    widths: smoothedWidths,
                    camera: camera,
                    color: color
                )
                meshes.append((vertices: vertices, isEraser: record.isEraser))
            }

            renderer?.clearOffscreenTexture()
            if !meshes.isEmpty {
                renderer?.batchCommit(strokes: meshes)
            }
        }

        // MARK: - Viewport-Driven Incremental Loading (PERS-04)

        /// Checks whether the viewport has moved enough to warrant a new DB query.
        ///
        /// Called from `draw(in:)` every frame, but debounced to at most once per 100 ms.
        /// Triggers an async DB load when center moves > 25% of viewport size or zoom
        /// changes > 20%. Merges new records and rebuilds the offscreen texture.
        private func checkViewportLoad() {
            let now = Date.timeIntervalSinceReferenceDate
            guard now - lastQueryTime >= queryDebounceInterval else { return }

            let vpSize = viewportSize()
            let vpW = Double(vpSize.x) / camera.z  // viewport width in world units
            let vpH = Double(vpSize.y) / camera.z  // viewport height in world units

            let centerMoved = abs(camera.x - lastViewportCenter.x) > vpW * viewportQueryThreshold
                           || abs(camera.y - lastViewportCenter.y) > vpH * viewportQueryThreshold
            let zoomChanged = abs(camera.z - lastViewportZoom) / max(lastViewportZoom, 1e-9) > 0.20

            guard centerMoved || zoomChanged else { return }

            lastQueryTime = now
            lastViewportCenter = SIMD2<Double>(camera.x, camera.y)
            lastViewportZoom = camera.z

            // Compute world-space viewport rect
            let halfW = vpW / 2.0
            let halfH = vpH / 2.0
            let viewportRect = CGRect(
                x: camera.x - halfW,
                y: camera.y - halfH,
                width: vpW,
                height: vpH
            )

            Task { [weak self] in
                guard let self = self, let db = self.database else { return }
                do {
                    let newRecords = try await db.loadStrokes(in: viewportRect)
                    await MainActor.run {
                        // Merge: add records not already present (dedup by ID)
                        var changed = false
                        for record in newRecords {
                            if self.allStrokeRecords[record.id] == nil {
                                self.allStrokeRecords[record.id] = record
                                changed = true
                            }
                        }
                        if changed {
                            let activeIDs = self.undoRedoStack.allActiveIDs
                            let activeRecords = activeIDs.compactMap { self.allStrokeRecords[$0] }
                            self.rebuildOffscreenTexture(from: activeRecords)
                        }
                    }
                } catch {
                    // Non-fatal: viewport load failure leaves existing strokes visible
                }
            }
        }

        // MARK: - UIGestureRecognizerDelegate

        /// CRITICAL: Allows pan + pinch simultaneously (research pitfall #6).
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            return true
        }

        // MARK: - MTKViewDelegate

        func draw(in view: MTKView) {
            // Check for viewport-driven incremental loading (PERS-04)
            checkViewportLoad()

            // Step 1: Check for completed stroke and commit to offscreen texture
            if let completedPoints = inputHandler.consumeCompletedStroke() {
                if completedPoints.count >= 2 {
                    let positions = completedPoints.map { SIMD2<Double>($0.x, $0.y) }
                    let widths = (0..<completedPoints.count).map {
                        CurveFitter.strokeWidth(at: $0, points: completedPoints)
                    }
                    let smoothed = CurveFitter.catmullRomSpline(points: positions)
                    let smoothedWidths = interpolateWidths(
                        original: widths,
                        originalCount: positions.count,
                        smoothedCount: smoothed.count
                    )
                    let color = SIMD4<Float>(0.1, 0.1, 0.1, 1.0)
                    let vertices = MeshGenerator.buildMesh(
                        points: smoothed,
                        widths: smoothedWidths,
                        camera: camera,
                        color: color
                    )
                    let isEraser = toolState.activeTool == .eraser
                    renderer?.commitStroke(vertices: vertices, isEraser: isEraser)

                    // Persist stroke to database and update undo stack (fire-and-forget)
                    let pointsCopy = completedPoints
                    Task { [weak self] in
                        guard let self = self, let db = self.database else { return }
                        do {
                            let id = try await db.saveStroke(points: pointsCopy, isEraser: isEraser)
                            await MainActor.run {
                                // Build bounding box for the new StrokeRecord
                                var minX = pointsCopy.first?.x ?? 0
                                var maxX = pointsCopy.first?.x ?? 0
                                var minY = pointsCopy.first?.y ?? 0
                                var maxY = pointsCopy.first?.y ?? 0
                                for p in pointsCopy {
                                    if p.x < minX { minX = p.x }
                                    if p.x > maxX { maxX = p.x }
                                    if p.y < minY { minY = p.y }
                                    if p.y > maxY { maxY = p.y }
                                }
                                let record = StrokeRecord(
                                    id: id,
                                    isEraser: isEraser,
                                    pointsBlob: encodePoints(pointsCopy),
                                    minX: minX, maxX: maxX,
                                    minY: minY, maxY: maxY
                                )
                                self.allStrokeRecords[id] = record
                                self.strokeCache[id] = (points: pointsCopy, isEraser: isEraser)
                                self.redoCache.removeAll()   // New stroke clears redo cache too
                                self.undoRedoStack.commitStroke(id: id)
                            }
                        } catch {
                            // Non-fatal: stroke visible on screen but not persisted
                        }
                    }
                }
                renderer?.clearActiveStroke()
            }

            // Step 2: Build active stroke preview from current in-progress input
            let committed = inputHandler.committedPoints
            let predicted = inputHandler.predictedPoints
            let allPoints = committed + predicted

            if allPoints.count >= 2 {
                let positions = allPoints.map { SIMD2<Double>($0.x, $0.y) }
                let widths = (0..<allPoints.count).map {
                    CurveFitter.strokeWidth(at: $0, points: allPoints)
                }
                let smoothed = CurveFitter.catmullRomSpline(points: positions)
                let smoothedWidths = interpolateWidths(
                    original: widths,
                    originalCount: positions.count,
                    smoothedCount: smoothed.count
                )
                let color = SIMD4<Float>(0.1, 0.1, 0.1, 1.0)
                let vertices = MeshGenerator.buildMesh(
                    points: smoothed,
                    widths: smoothedWidths,
                    camera: camera,
                    color: color
                )
                renderer?.updateActiveStroke(vertices: vertices)
            } else {
                renderer?.clearActiveStroke()
            }

            // Step 3: Render frame
            renderer?.draw(in: view)
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            renderer?.mtkView(view, drawableSizeWillChange: size)
        }

        // MARK: - Private helpers

        /// Returns the current viewport size in pixels from the MTKView drawable size.
        ///
        /// Falls back to (1024, 1366) if the view is not yet attached (iPad Pro 12.9" default).
        private func viewportSize() -> SIMD2<Float> {
            if let size = mtkView?.drawableSize, size.width > 0 {
                return SIMD2<Float>(Float(size.width), Float(size.height))
            }
            return SIMD2<Float>(1024, 1366) // iPad Pro fallback
        }

        /// Linear interpolation of widths from original point count to smoothed point count.
        ///
        /// CurveFitter produces many more points than the original input; this maps
        /// original per-point widths onto the smoothed curve proportionally.
        private func interpolateWidths(original: [Float], originalCount: Int, smoothedCount: Int) -> [Float] {
            guard smoothedCount > 0, originalCount > 0 else { return [] }
            return (0..<smoothedCount).map { i in
                let t = Float(i) / max(1, Float(smoothedCount - 1))
                let srcIdx = t * Float(originalCount - 1)
                let lo = Int(srcIdx)
                let hi = min(lo + 1, originalCount - 1)
                let frac = srcIdx - Float(lo)
                return original[lo] * (1 - frac) + original[hi] * frac
            }
        }
    }
}
