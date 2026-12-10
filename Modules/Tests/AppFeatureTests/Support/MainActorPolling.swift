import Testing

/// Lets queued main-actor work (stream consumers, clock-resumed tasks) run, without wall-clock delays.
/// Records an issue and returns false when the condition never holds.
@MainActor
@discardableResult
func waitUntil(_ condition: @MainActor () -> Bool,
               maxYields: Int = 10_000,
               sourceLocation: SourceLocation = #_sourceLocation) async -> Bool {
    for _ in 0..<maxYields {
        if condition() { return true }
        await Task.yield()
    }
    if condition() { return true }
    Issue.record("Condition not met after \(maxYields) yields", sourceLocation: sourceLocation)
    return false
}

/// Drains pending main-actor work so a test can assert that something did *not* happen.
@MainActor
func drainMainActor(yields: Int = 200) async {
    for _ in 0..<yields { await Task.yield() }
}
