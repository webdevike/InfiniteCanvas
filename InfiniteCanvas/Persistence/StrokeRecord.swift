import Foundation

/// A value type representing a persisted stroke loaded from the database.
///
/// StrokeRecord holds the database row ID, the isEraser flag, packed BLOB of
/// point data, and the precomputed bounding box used for R-tree spatial queries.
struct StrokeRecord {
    /// Primary key from the `strokes` SQLite table.
    let id: Int64
    /// True if this stroke was drawn with the eraser tool.
    let isEraser: Bool
    /// Packed binary point data — N * 20 bytes per point (x: Double, y: Double, pressure: Float).
    let pointsBlob: Data
    /// World-space bounding box (precomputed on save).
    let minX: Double
    let maxX: Double
    let minY: Double
    let maxY: Double
}

// MARK: - BLOB Encode/Decode

/// Encodes an array of StrokePoints into compact binary Data.
///
/// Each point occupies exactly 20 bytes: 8 bytes for x (Double), 8 bytes for y (Double),
/// and 4 bytes for pressure (Float). Fields like touchType, altitude, and azimuth are
/// intentionally omitted — they are only needed during live drawing.
func encodePoints(_ points: [StrokePoint]) -> Data {
    var data = Data(capacity: points.count * 20)
    for p in points {
        withUnsafeBytes(of: p.x)        { data.append(contentsOf: $0) }  // 8 bytes
        withUnsafeBytes(of: p.y)        { data.append(contentsOf: $0) }  // 8 bytes
        withUnsafeBytes(of: p.pressure) { data.append(contentsOf: $0) }  // 4 bytes
    }
    return data
}

/// Decodes compact binary Data back into (x, y, pressure) tuples.
///
/// Expects the same 20-byte-per-point layout produced by `encodePoints`.
/// Returns an empty array if the data length is not a multiple of 20.
func decodePoints(_ data: Data) -> [(x: Double, y: Double, pressure: Float)] {
    let stride = 20
    guard data.count % stride == 0 else { return [] }
    return (0..<data.count / stride).map { i in
        let base = i * stride
        let x = data.withUnsafeBytes { $0.load(fromByteOffset: base,      as: Double.self) }
        let y = data.withUnsafeBytes { $0.load(fromByteOffset: base + 8,  as: Double.self) }
        let p = data.withUnsafeBytes { $0.load(fromByteOffset: base + 16, as: Float.self)  }
        return (x, y, p)
    }
}
