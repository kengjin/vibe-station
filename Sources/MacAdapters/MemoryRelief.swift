import Darwin

/// Hands freed heap pages back to macOS after a burst of work.
///
/// A save or restore reads every window and encodes JSON, which leaves freed
/// but still-dirty malloc pages behind. They count toward the app's footprint
/// until released. Called only after that work, never on a timer.
enum MemoryRelief {
    static func releaseFreePages() {
        _ = malloc_zone_pressure_relief(nil, 0)
    }
}
