import Foundation

struct CampusClass: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    /// Calendar weekday: Sunday = 1, Monday = 2.
    var weekday: Int
    var startMinute: Int
    var endMinute: Int
    var buildingNumber: String
    var room: String
    var colorIndex: Int = 0
    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && title.count <= 80 &&
        (1...7).contains(weekday) && (0..<1440).contains(startMinute) &&
        (1...1440).contains(endMinute) && endMinute > startMinute
    }
}

struct CampusPlannerData: Codable, Equatable {
    var classes: [CampusClass] = []
    var favoriteBuildings: Set<String> = []
}

enum CampusPlanning {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ko_KR")
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }
    static func time(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
    static func minute(of date: Date, calendar: Calendar) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }
    static func conflicts(_ candidate: CampusClass, with classes: [CampusClass]) -> Bool {
        classes.contains { $0.id != candidate.id && $0.weekday == candidate.weekday && $0.isValid &&
            candidate.startMinute < $0.endMinute && $0.startMinute < candidate.endMinute }
    }
    static func nextClass(_ classes: [CampusClass], on date: Date, calendar: Calendar) -> CampusClass? {
        let weekday = calendar.component(.weekday, from: date), now = minute(of: date, calendar: calendar)
        return classes.filter { $0.isValid && $0.weekday == weekday && $0.startMinute > now }
            .min { $0.startMinute < $1.startMinute }
    }
}

struct CampusBuildingPhoto: Codable {
    let buildingID: String
    let photoURL: String
    let sourceURL: String
    let credit: String
    let checkedAt: String
    let assetName: String?
    let sha256: String?
    static let all = PlaceResources.decode("building_photos", as: [CampusBuildingPhoto].self) ?? []
    static func photo(for building: CampusBuilding) -> Self? { all.first { $0.buildingID == building.id } }
    var remoteURL: URL? {
        guard let url = URL(string: photoURL), url.scheme == "https", url.host == "map.snu.ac.kr",
              url.path.hasPrefix("/api/upload/") else { return nil }
        return url
    }
}
