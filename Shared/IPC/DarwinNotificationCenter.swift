import Foundation

/// Thread-safe cross-process Darwin notification bridge used between
/// Cevirmen, CevirmenBroadcastExtension, and CevirmenLiveActivityExtension.
public final class DarwinNotificationCenter: @unchecked Sendable {
    public static let shared = DarwinNotificationCenter()

    private let lock = NSLock()
    private var handlers: [String: [UUID: () -> Void]] = [:]
    private var registeredNames: Set<String> = []

    private init() {}

    public func post(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(name as CFString),
            nil,
            nil,
            true
        )
    }

    @discardableResult
    public func addObserver(for name: String, handler: @escaping () -> Void) -> UUID {
        let token = UUID()
        var needsSystemRegistration = false

        lock.lock()
        var nameHandlers = handlers[name] ?? [:]
        nameHandlers[token] = handler
        handlers[name] = nameHandlers

        if !registeredNames.contains(name) {
            registeredNames.insert(name)
            needsSystemRegistration = true
        }
        lock.unlock()

        if needsSystemRegistration {
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            let observer = UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque())
            CFNotificationCenterAddObserver(
                center,
                observer,
                { _, _, cfName, _, _ in
                    guard let cfName else { return }
                    let notificationName = cfName.rawValue as String
                    DarwinNotificationCenter.shared.dispatch(name: notificationName)
                },
                name as CFString,
                nil,
                .deliverImmediately
            )
        }

        return token
    }

    public func removeObserver(name: String, token: UUID) {
        var shouldUnregister = false

        lock.lock()
        handlers[name]?.removeValue(forKey: token)
        if handlers[name]?.isEmpty == true {
            handlers.removeValue(forKey: name)
            registeredNames.remove(name)
            shouldUnregister = true
        }
        lock.unlock()

        if shouldUnregister {
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            let observer = UnsafeRawPointer(Unmanaged.passUnretained(self).toOpaque())
            CFNotificationCenterRemoveObserver(
                center,
                observer,
                CFNotificationName(name as CFString),
                nil
            )
        }
    }

    private func dispatch(name: String) {
        lock.lock()
        let callbacks = handlers[name].map { Array($0.values) } ?? []
        lock.unlock()

        for callback in callbacks {
            callback()
        }
    }
}
