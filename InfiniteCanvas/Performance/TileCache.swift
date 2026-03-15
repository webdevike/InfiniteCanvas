/// A tile coordinate used as a cache key.
struct TileID: Hashable {
    let x: Int
    let y: Int
}

/// A generic least-recently-used (LRU) tile cache with a bounded capacity.
///
/// When the cache exceeds `maxTiles`, the least-recently-used entry is evicted.
/// Accessing a key via `get` promotes it to the most-recently-used position.
///
/// - Note: Not thread-safe. Callers must synchronize access if needed.
final class TileCache<T> {

    // MARK: - Properties

    private let maxTiles: Int
    /// Storage mapping key → value.
    private var storage: [TileID: T] = [:]
    /// Ordered keys: index 0 = most recently used, last index = least recently used.
    private var order: [TileID] = []

    // MARK: - Init

    /// Creates a new TileCache with the given maximum capacity.
    /// - Parameter maxTiles: Maximum number of tiles to keep in the cache.
    init(maxTiles: Int) {
        precondition(maxTiles > 0, "maxTiles must be positive")
        self.maxTiles = maxTiles
    }

    // MARK: - Public API

    /// Returns the cached value for the given key, or `nil` if not present.
    /// Accessing a key promotes it to the most-recently-used position.
    func get(_ key: TileID) -> T? {
        guard let value = storage[key] else { return nil }
        touch(key)
        return value
    }

    /// Stores `value` for `key`.
    ///
    /// If `key` already exists, its value is updated and it becomes MRU.
    /// If the cache is at capacity, the LRU entry is evicted before inserting.
    func set(_ key: TileID, value: T) {
        if storage[key] != nil {
            // Key already present — update value and move to MRU.
            storage[key] = value
            touch(key)
        } else {
            // New key — evict LRU if at capacity.
            if order.count >= maxTiles {
                evictLRU()
            }
            storage[key] = value
            order.insert(key, at: 0)
        }
    }

    // MARK: - Private

    /// Moves an existing key to the MRU (front) position.
    private func touch(_ key: TileID) {
        if let idx = order.firstIndex(of: key) {
            order.remove(at: idx)
        }
        order.insert(key, at: 0)
    }

    /// Evicts the LRU (back) entry from storage and order list.
    private func evictLRU() {
        guard let lruKey = order.last else { return }
        order.removeLast()
        storage.removeValue(forKey: lruKey)
    }
}
