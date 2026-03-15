import Foundation
import SQLite3

// MARK: - Errors

enum DatabaseError: Error {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case bindFailed
    case invalidData
}

// MARK: - DatabaseActor

/// All SQLite access (reads and writes) serialized through a Swift actor.
///
/// The actor prevents data races at compile time and ensures SQLite is never
/// called from the Metal draw thread or the main thread.
///
/// Schema:
/// - `strokes` table: (id INTEGER PRIMARY KEY AUTOINCREMENT, is_eraser INTEGER, points_blob BLOB)
/// - `strokes_rtree` virtual table: rtree_i32(id, min_x, max_x, min_y, max_y)
///
/// The two tables are linked by rowid. The R-tree uses integer coordinates
/// scaled by 1,000 from Double world-space to preserve sub-millimeter precision.
actor StrokeDatabase {

    // MARK: - Properties

    private var db: OpaquePointer?

    /// Coordinate scale factor for rtree_i32.
    /// Multiply world Double by 1_000, then cast to Int32.
    /// This gives 0.001-unit precision over a canvas radius of ~2 million world units.
    private let rtreeScale: Double = 1_000.0

    // MARK: - Init / Deinit

    /// Opens (or creates) a SQLite database at `path`.
    ///
    /// Use `":memory:"` for an in-memory database (tests, no file I/O needed).
    ///
    /// - Throws: `DatabaseError.openFailed` if the database cannot be opened.
    init(path: String) throws {
        guard sqlite3_open(path, &db) == SQLITE_OK, db != nil else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            throw DatabaseError.openFailed(msg)
        }
        try configure()
        try createSchema()
    }

    deinit {
        if let db = db {
            sqlite3_close(db)
        }
    }

    // MARK: - Configuration

    private func configure() throws {
        // WAL mode: safe concurrent reads with writes, better write throughput.
        sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil)
        // NORMAL synchronous with WAL is safe and faster than FULL.
        sqlite3_exec(db, "PRAGMA synchronous=NORMAL;", nil, nil, nil)
    }

    private func createSchema() throws {
        let strokesSQL = """
            CREATE TABLE IF NOT EXISTS strokes (
                id          INTEGER PRIMARY KEY AUTOINCREMENT,
                is_eraser   INTEGER NOT NULL DEFAULT 0,
                points_blob BLOB    NOT NULL
            );
            """
        let rtreeSQL = """
            CREATE VIRTUAL TABLE IF NOT EXISTS strokes_rtree USING rtree_i32(
                id,
                min_x, max_x,
                min_y, max_y
            );
            """
        try exec(strokesSQL)
        try exec(rtreeSQL)
    }

    // MARK: - Public API

    /// Saves a completed stroke to both the `strokes` and `strokes_rtree` tables.
    ///
    /// The bounding box is computed from the point array before encoding.
    /// An empty points array is allowed (the row is still inserted).
    ///
    /// - Returns: The row ID of the newly inserted stroke (always > 0).
    func saveStroke(points: [StrokePoint], isEraser: Bool) throws -> Int64 {
        // Compute bounding box
        var minX = points.first?.x ?? 0
        var maxX = points.first?.x ?? 0
        var minY = points.first?.y ?? 0
        var maxY = points.first?.y ?? 0
        for p in points {
            if p.x < minX { minX = p.x }
            if p.x > maxX { maxX = p.x }
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }

        let blob = encodePoints(points)

        // INSERT into strokes
        let insertSQL = "INSERT INTO strokes (is_eraser, points_blob) VALUES (?, ?);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed("saveStroke strokes")
        }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_int(stmt, 1, isEraser ? 1 : 0)
        blob.withUnsafeBytes { ptr in
            _ = sqlite3_bind_blob(stmt, 2, ptr.baseAddress, Int32(blob.count), SQLITE_TRANSIENT)
        }

        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw DatabaseError.stepFailed("saveStroke strokes")
        }

        let rowid = sqlite3_last_insert_rowid(db)

        // INSERT into strokes_rtree
        let rtreeSQL = "INSERT INTO strokes_rtree (id, min_x, max_x, min_y, max_y) VALUES (?, ?, ?, ?, ?);"
        var rtreeStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, rtreeSQL, -1, &rtreeStmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed("saveStroke rtree")
        }
        defer { sqlite3_finalize(rtreeStmt) }

        sqlite3_bind_int64(rtreeStmt, 1, rowid)
        sqlite3_bind_int(rtreeStmt, 2, scaledInt(minX))
        sqlite3_bind_int(rtreeStmt, 3, scaledInt(maxX))
        sqlite3_bind_int(rtreeStmt, 4, scaledInt(minY))
        sqlite3_bind_int(rtreeStmt, 5, scaledInt(maxY))

        guard sqlite3_step(rtreeStmt) == SQLITE_DONE else {
            throw DatabaseError.stepFailed("saveStroke rtree")
        }

        return rowid
    }

    /// Loads all strokes from the database in insertion order (ascending id).
    func loadAllStrokes() throws -> [StrokeRecord] {
        let sql = """
            SELECT s.id, s.is_eraser, s.points_blob,
                   r.min_x, r.max_x, r.min_y, r.max_y
            FROM strokes s
            JOIN strokes_rtree r ON s.id = r.id
            ORDER BY s.id ASC;
            """
        return try queryStrokes(sql: sql, bindParams: nil)
    }

    /// Loads strokes whose bounding boxes overlap the given viewport rectangle.
    ///
    /// Uses the `strokes_rtree` R-tree index for O(log n) spatial query.
    /// Only strokes overlapping the viewport are returned; strokes entirely outside are excluded.
    func loadStrokes(in viewport: CGRect) throws -> [StrokeRecord] {
        let scaledMinX = scaledInt(Double(viewport.minX))
        let scaledMaxX = scaledInt(Double(viewport.maxX))
        let scaledMinY = scaledInt(Double(viewport.minY))
        let scaledMaxY = scaledInt(Double(viewport.maxY))

        // R-tree overlap condition: stroke overlaps viewport when
        //   stroke.min_x <= viewport.maxX  AND  stroke.max_x >= viewport.minX
        //   stroke.min_y <= viewport.maxY  AND  stroke.max_y >= viewport.minY
        let sql = """
            SELECT s.id, s.is_eraser, s.points_blob,
                   r.min_x, r.max_x, r.min_y, r.max_y
            FROM strokes s
            JOIN strokes_rtree r ON s.id = r.id
            WHERE r.min_x <= ? AND r.max_x >= ?
              AND r.min_y <= ? AND r.max_y >= ?
            ORDER BY s.id ASC;
            """

        return try queryStrokes(sql: sql) { stmt in
            sqlite3_bind_int(stmt, 1, scaledMaxX)
            sqlite3_bind_int(stmt, 2, scaledMinX)
            sqlite3_bind_int(stmt, 3, scaledMaxY)
            sqlite3_bind_int(stmt, 4, scaledMinY)
        }
    }

    /// Deletes a stroke from both `strokes` and `strokes_rtree` tables.
    ///
    /// SQLite does not automatically cascade deletes to virtual tables,
    /// so both tables are updated explicitly.
    func deleteStroke(id: Int64) throws {
        try exec("DELETE FROM strokes_rtree WHERE id = \(id);")
        try exec("DELETE FROM strokes WHERE id = \(id);")
    }

    // MARK: - Private Helpers

    /// Scales a Double world coordinate to an Int32 for rtree_i32 insertion.
    private func scaledInt(_ v: Double) -> Int32 {
        Int32(clamping: Int64(v * rtreeScale))
    }

    /// Executes a non-returning SQL statement.
    private func exec(_ sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &errMsg) == SQLITE_OK else {
            let msg = errMsg.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(errMsg)
            throw DatabaseError.stepFailed(msg)
        }
    }

    /// Runs a SELECT query and converts each row to a StrokeRecord.
    private func queryStrokes(
        sql: String,
        bindParams: ((OpaquePointer) -> Void)?
    ) throws -> [StrokeRecord] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed("queryStrokes")
        }
        defer { sqlite3_finalize(stmt) }

        bindParams?(stmt!)

        var records: [StrokeRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id        = sqlite3_column_int64(stmt, 0)
            let isEraser  = sqlite3_column_int(stmt, 1) != 0
            let blobPtr   = sqlite3_column_blob(stmt, 2)
            let blobSize  = sqlite3_column_bytes(stmt, 2)
            let scaledMinX = sqlite3_column_int(stmt, 3)
            let scaledMaxX = sqlite3_column_int(stmt, 4)
            let scaledMinY = sqlite3_column_int(stmt, 5)
            let scaledMaxY = sqlite3_column_int(stmt, 6)

            let blob: Data
            if let ptr = blobPtr, blobSize > 0 {
                blob = Data(bytes: ptr, count: Int(blobSize))
            } else {
                blob = Data()
            }

            let record = StrokeRecord(
                id: id,
                isEraser: isEraser,
                pointsBlob: blob,
                minX: Double(scaledMinX) / rtreeScale,
                maxX: Double(scaledMaxX) / rtreeScale,
                minY: Double(scaledMinY) / rtreeScale,
                maxY: Double(scaledMaxY) / rtreeScale
            )
            records.append(record)
        }
        return records
    }
}
