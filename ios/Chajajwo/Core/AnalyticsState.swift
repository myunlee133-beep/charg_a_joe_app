import Foundation

/// First-party measurement state. All elapsed time is monotonic and supplied by the host.
final class AnalyticsState {
    static let screens: Set<String> = ["home", "dining", "dining_detail", "cafes", "cafe_detail", "building", "facilities", "shuttle", "search", "directions", "studyrooms", "treasure", "settings", "profile", "auth", "other"]
    struct Event: Codable {
        let id, visitor, session, owner, name, screen, platform, version, environment: String
        let wall: Date
        let seconds: Int
        var payload: [String: Any] {
            ["id": id, "visitor_id": visitor, "session_id": session, "name": name, "screen": screen,
             "platform": platform, "app_version": version, "environment": environment,
             "occurred_at": ISO8601DateFormatter().string(from: wall), "active_seconds": seconds]
        }
    }
    private struct Saved: Codable { let visitor, owner, environment: String; let events: [Event] }
    private let platform, version, environment: String
    private(set) var consent = false, foreground = false
    private(set) var visitor = "", session = "", owner = "", screen = "home"
    private(set) var queue: [Event] = []
    private var anchor: TimeInterval = 0
    private var backgroundAt: TimeInterval?

    init(platform: String = "ios", version: String, environment: String) {
        self.platform = platform; self.version = String(version.prefix(32)); self.environment = environment
    }
    func setConsent(_ allow: Bool, elapsed: TimeInterval, wall: Date) {
        guard consent != allow else { return }
        consent = allow; queue = []; session = ""; visitor = allow ? UUID().uuidString : ""; anchor = elapsed
        if allow && foreground { enter(screen, elapsed: elapsed, wall: wall) }
    }
    func identity(_ next: String, elapsed: TimeInterval, wall: Date) {
        guard next != owner else { return }
        queue = []; owner = next; session = ""; visitor = consent ? UUID().uuidString : ""; anchor = elapsed
        if consent && foreground { enter(screen, elapsed: elapsed, wall: wall) }
    }
    func resume(_ next: String, elapsed: TimeInterval, wall: Date) {
        guard !foreground else { changeScreen(next, elapsed: elapsed, wall: wall); return }
        foreground = true
        if let b = backgroundAt, elapsed < b || elapsed - b >= 1800 { session = "" }
        enter(next, elapsed: elapsed, wall: wall)
    }
    func pause(elapsed: TimeInterval, wall: Date) {
        guard foreground else { return }
        tick(elapsed: elapsed, wall: wall); foreground = false; backgroundAt = elapsed; anchor = elapsed
    }
    func changeScreen(_ next: String, elapsed: TimeInterval, wall: Date) {
        guard Self.screens.contains(next), next != screen else { return }
        if foreground { tick(elapsed: elapsed, wall: wall) }
        screen = next; anchor = elapsed
        if consent && foreground { ensureSession(wall); add("screen_view", wall: wall) }
    }
    private func enter(_ next: String, elapsed: TimeInterval, wall: Date) {
        screen = Self.screens.contains(next) ? next : "other"; anchor = elapsed
        if consent { ensureSession(wall); add("screen_view", wall: wall) }
    }
    private func ensureSession(_ wall: Date) {
        if session.isEmpty { session = UUID().uuidString; add("session_start", wall: wall) }
    }
    func tick(elapsed: TimeInterval, wall: Date) {
        guard foreground && consent else { anchor = elapsed; return }
        let delta = max(0, elapsed - anchor), seconds = Int(min(60, delta.rounded(.down)))
        if seconds > 0 { add("engagement", wall: wall, seconds: seconds); anchor = delta > 60 ? elapsed : anchor + Double(seconds) }
    }
    private func add(_ name: String, wall: Date, seconds: Int = 0) {
        queue.append(Event(id: UUID().uuidString, visitor: visitor, session: session, owner: owner, name: name, screen: screen, platform: platform, version: version, environment: environment, wall: wall, seconds: seconds))
        if queue.count > 200 { queue.removeFirst(queue.count - 200) }
    }
    func batch(wall: Date) -> [Event] {
        queue.removeAll { $0.owner != owner || wall.timeIntervalSince($0.wall) > 86400 || $0.wall.timeIntervalSince(wall) > 120 }
        return Array(queue.prefix(50))
    }
    func acknowledge(_ ids: Set<String>) { queue.removeAll { ids.contains($0.id) } }
    func persisted() -> Data? { try? JSONEncoder().encode(Saved(visitor: visitor, owner: owner, environment: environment, events: queue)) }
    func restore(_ data: Data?, wall: Date) {
        guard consent, let data, let saved = try? JSONDecoder().decode(Saved.self, from: data), saved.owner == owner,
              saved.environment == environment, UUID(uuidString: saved.visitor) != nil else { return }
        visitor = saved.visitor
        queue = Array(saved.events.filter { Self.screens.contains($0.screen) && $0.environment == environment }.prefix(200))
        _ = batch(wall: wall)
    }
}
