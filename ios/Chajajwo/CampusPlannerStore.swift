import SwiftUI
import UserNotifications

final class CampusPlannerStore: ObservableObject {
    @Published private(set) var data: CampusPlannerData
    private let defaults: UserDefaults
    private let key = "cj_campus_planner_v1"
    static let shared = CampusPlannerStore()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let saved = defaults.data(forKey: key), let decoded = try? JSONDecoder().decode(CampusPlannerData.self, from: saved) {
            data = decoded
            data.classes = decoded.classes.filter(\.isValid)
        } else { data = CampusPlannerData() }
    }

    private func save() {
        if let encoded = try? JSONEncoder().encode(data) { defaults.set(encoded, forKey: key) }
    }
    func toggleFavorite(_ building: CampusBuilding) {
        if data.favoriteBuildings.contains(building.id) { data.favoriteBuildings.remove(building.id) }
        else { data.favoriteBuildings.insert(building.id) }
        save()
    }
    func upsert(_ item: CampusClass) {
        guard item.isValid else { return }
        data.classes.removeAll { $0.id == item.id }; data.classes.append(item); save()
    }
    func removeClass(_ id: UUID) { data.classes.removeAll { $0.id == id }; save() }
}

/// Visit tasks and their reminders were removed. Cancels alerts scheduled by
/// older builds once, so nothing fires for a feature that no longer exists.
enum RetiredVisitReminders {
    private static let doneKey = "cj_visit_reminders_retired_v1"
    static func retire(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: doneKey) else { return }
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            center.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier).filter { $0.hasPrefix("campus-visit-") })
        }
        center.getDeliveredNotifications { delivered in
            center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier).filter { $0.hasPrefix("campus-visit-") })
        }
        defaults.removeObject(forKey: "cj_pending_visit_building")
        defaults.set(true, forKey: doneKey)
    }
}
