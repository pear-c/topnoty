/// Delayed main-actor work, injected so timer behaviour can be tested without wall-clock sleeps.
@MainActor
struct NotchScheduler {
    typealias Cancel = @MainActor () -> Void

    let schedule: @MainActor (Duration, @escaping @MainActor () -> Void) -> Cancel

    static let live = NotchScheduler { delay, action in
        let task = Task { @MainActor in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            action()
        }
        return { task.cancel() }
    }
}
