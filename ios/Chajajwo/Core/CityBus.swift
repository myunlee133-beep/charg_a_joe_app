import Foundation

/// 서울 시내버스 5511·5516·5513 실시간 위치. 서울시 공식 버스 지도(bus.go.kr/app)가 쓰는 공개 요청이며
/// WGS84 좌표(posY/posX)를 그대로 준다. 교내순환 셔틀 추정 위치와는 따로 관리한다.
struct CityBusRoute: Hashable {
    let number: String
    let id: String
    var endpoint: URL { URL(string: "https://bus.go.kr/sbus/bus/selectBusposByRtid.do?routeId=\(id)&isLowBus=N")! }
    static let all = [CityBusRoute(number: "5511", id: "100100250"),
                      CityBusRoute(number: "5516", id: "100100253"),
                      CityBusRoute(number: "5513", id: "100100251")]
}

struct CityBusVehicle: Identifiable, Equatable {
    let route: CityBusRoute
    let vehicleID: String
    let plate: String
    let direction: String
    let coordinate: CampusCoordinate
    let sourceDate: Date
    /// 원본 관측 시각을 단조 시계(systemUptime)로 옮긴 값. 기기 시계가 틀려도 나이가 흔들리지 않는다.
    let observedAt: Double
    var id: String { route.number + ":" + vehicleID }
    func age(at now: Double) -> Double { max(0, now - observedAt) }
}

struct CityBusSnapshot {
    let checkedAt: Date
    let vehicles: [CityBusVehicle]
}

enum CityBusFeed {
    static let staleSeconds = 90.0
    static let pollSeconds = 10.0  // 원본 차량 위치는 대개 10~20초마다 갱신된다(2026-12 실측)
    struct Failure: Error { let reason: String }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Seoul")
        f.dateFormat = format
        f.isLenient = false
        return f
    }
    private static let responseTime = [formatter("yyyy-MM-dd'T'HH:mm:ss.SSS"), formatter("yyyy-MM-dd'T'HH:mm:ss")]
    private static let vehicleTime = formatter("yyyyMMddHHmmss")

    private static func string(_ value: Any?) -> String? {
        switch value {
        case let s as String: s
        case let n as NSNumber: n.stringValue
        default: nil
        }
    }

    /// - Parameters:
    ///   - reference: 응답을 받은 순간의 서버 기준 현재 시각(HTTP Date 헤더 기준).
    ///   - receivedAt: 같은 순간의 systemUptime.
    static func parse(route: CityBusRoute, data: Data, reference: Date, receivedAt: Double) throws -> CityBusSnapshot {
        guard data.count <= 262_144,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = root["ResponseVO"] as? [String: Any] else { throw Failure(reason: "형식 오류") }
        guard string(response["code"]) == "0" else { throw Failure(reason: "원본 오류") }
        guard let stamp = string(response["timestamp"]),
              let checkedAt = responseTime.lazy.compactMap({ $0.date(from: stamp) }).first else { throw Failure(reason: "시각 오류") }
        let responseAge = reference.timeIntervalSince(checkedAt)
        guard responseAge >= -5, responseAge < staleSeconds else { throw Failure(reason: "오래된 응답") }
        guard let rows = (response["data"] as? [String: Any])?["resultList"] as? [Any] else { throw Failure(reason: "형식 오류") }
        guard rows.count <= 256 else { throw Failure(reason: "응답이 너무 큼") }
        var vehicles: [CityBusVehicle] = [], seen = Set<String>()
        for case let row as [String: Any] in rows {
            // 차량 하나가 깨져 있어도 다른 차량·노선은 계속 보여 준다.
            guard string(row["rtId"]) == route.id, string(row["isrunyn"]) == "1",
                  let id = string(row["vehId"]), (1...12).contains(id.count), id.allSatisfy(\.isASCII), id.allSatisfy(\.isNumber),
                  let lat = (row["posY"] as? NSNumber)?.doubleValue, let lng = (row["posX"] as? NSNumber)?.doubleValue,
                  lat.isFinite, lng.isFinite, (37...38).contains(lat), (126...128).contains(lng),
                  let tm = string(row["dataTm"]), let source = vehicleTime.date(from: tm) else { continue }
            let age = reference.timeIntervalSince(source)
            guard age >= -5, age < staleSeconds, seen.insert(id).inserted else { continue }
            vehicles.append(CityBusVehicle(route: route, vehicleID: id, plate: string(row["plainNo"]) ?? "",
                                           direction: string(row["adirection"]) ?? "",
                                           coordinate: CampusCoordinate(latitude: lat, longitude: lng),
                                           sourceDate: source, observedAt: receivedAt - max(0, age)))
        }
        if !rows.isEmpty && vehicles.isEmpty { throw Failure(reason: "현재 위치 없음") }
        return CityBusSnapshot(checkedAt: checkedAt, vehicles: vehicles)
    }
}

/// 노선별 관측 기록. 오류나 필터 전환이 있어도 각 관측은 원래 수명(90초)만큼만 남는다.
struct CityBusState {
    let route: CityBusRoute
    private var vehicles: [String: CityBusVehicle] = [:]
    private(set) var checkedAt: Date?
    private(set) var failed = false
    init(route: CityBusRoute) { self.route = route }

    @discardableResult mutating func accept(_ snapshot: CityBusSnapshot) -> Bool {
        if let checkedAt, snapshot.checkedAt <= checkedAt { return false }  // 되감긴 응답은 수명을 늘리지 못한다
        for next in snapshot.vehicles where next.route == route {
            if let previous = vehicles[next.vehicleID] {
                guard next.sourceDate > previous.sourceDate else { continue }
                let seconds = next.sourceDate.timeIntervalSince(previous.sourceDate)
                // 버스가 낼 수 없는 속도의 순간이동은 GPS 튐으로 보고 버린다.
                guard previous.coordinate.distance(to: next.coordinate) <= 60 + 45 * seconds else { continue }
            }
            vehicles[next.vehicleID] = next
        }
        checkedAt = snapshot.checkedAt; failed = false
        return true
    }

    mutating func fail() { failed = true }

    mutating func positions(at now: Double) -> [CityBusVehicle] {
        vehicles = vehicles.filter { $0.value.age(at: now) < CityBusFeed.staleSeconds }
        return vehicles.values.sorted { $0.vehicleID < $1.vehicleID }
    }

    func isLastKnown(_ vehicle: CityBusVehicle, at now: Double) -> Bool {
        failed || vehicle.age(at: now) >= 30 || checkedAt.map { vehicle.sourceDate < $0.addingTimeInterval(-30) } ?? false
    }

    mutating func status(at now: Double) -> String {
        let current = positions(at: now)
        if !current.isEmpty {
            return "\(current.count)대 · " + (current.contains { isLastKnown($0, at: now) } ? "갱신 지연 · 마지막 확인 위치" : "실시간 위치")
        }
        if failed { return "위치를 불러오지 못했어요 · 재연결 중" }
        return checkedAt == nil ? "실시간 위치 확인 중" : "제공된 차량 위치가 없어요"
    }
}

/// 55xx 노선의 도로 좌표(서울시 버스 지도 경로, Resources/city_bus_paths.json). 버스를 이 선 위로만 움직인다.
/// 경로는 기점→회차→기점 한 바퀴이며, 끝점과 시작점을 이어 고리로 다룬다.
struct CityBusPath {
    let points: [CampusCoordinate]
    private let starts: [Double]   // 각 점까지의 누적 거리(m)
    let length: Double             // 닫는 구간까지 포함한 한 바퀴 길이

    /// 도로에서 이보다 멀리 떨어진 관측은 경로로 붙이지 않는다(우회·데이터 오류).
    static let snapRadius = 40.0
    /// 이만큼 뒤로 물러난 관측은 GPS 흔들림으로 보고 거의 제자리로 친다.
    static let backwardTolerance = 50.0

    init?(points: [CampusCoordinate]) {
        guard points.count >= 2, points.allSatisfy(\.isValid) else { return nil }
        var starts = [0.0]
        for (a, b) in zip(points, points.dropFirst()) { starts.append(starts.last! + a.distance(to: b)) }
        self.points = points
        self.starts = starts
        self.length = starts.last! + points.last!.distance(to: points[0])
        guard length > 0 else { return nil }
    }

    static let all: [String: CityBusPath] = {
        struct File: Decodable { let routes: [String: [[Double]]] }
        guard let url = PlaceResources.bundle.url(forResource: "city_bus_paths", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [:] }
        return file.routes.compactMapValues { raw in
            CityBusPath(points: raw.compactMap { $0.count == 2 ? CampusCoordinate(latitude: $0[0], longitude: $0[1]) : nil })
        }
    }()

    /// a에서 경로 진행 방향으로 b까지 가는 거리(0..<length).
    func forward(from a: Double, to b: Double) -> Double {
        let d = (b - a).truncatingRemainder(dividingBy: length)
        return d < 0 ? d + length : d
    }

    func coordinate(at distance: Double) -> CampusCoordinate {
        let s = forward(from: 0, to: distance)
        var lo = 0, hi = starts.count - 1          // 마지막 starts[i] <= s 인 i
        while lo < hi { let mid = (lo + hi + 1) / 2; if starts[mid] <= s { lo = mid } else { hi = mid - 1 } }
        let a = points[lo], b = points[(lo + 1) % points.count]
        let segment = (lo + 1 < starts.count ? starts[lo + 1] : length) - starts[lo]
        let t = segment > 0 ? min(1, (s - starts[lo]) / segment) : 0
        return CampusCoordinate(latitude: a.latitude + (b.latitude - a.latitude) * t,
                                longitude: a.longitude + (b.longitude - a.longitude) * t)
    }

    /// 관측 좌표를 경로 위 거리로 바꾼다. 같은 도로를 오가는 구간이 겹치므로, 직전 위치(after)가 있으면
    /// 그 앞쪽 후보를 고른다. 조금 뒤로 흔들린 관측은 거의 제자리로 본다.
    func locate(_ c: CampusCoordinate, after hint: Double? = nil) -> Double? {
        let cosLat = cos(c.latitude * .pi / 180)
        func xy(_ p: CampusCoordinate) -> (Double, Double) {
            ((p.longitude - c.longitude) * 111195 * cosLat, (p.latitude - c.latitude) * 111195)
        }
        var best: (key: Double, s: Double)?
        for i in points.indices {
            let (ax, ay) = xy(points[i]), (bx, by) = xy(points[(i + 1) % points.count])
            let dx = bx - ax, dy = by - ay, len2 = dx * dx + dy * dy
            let t = len2 > 0 ? min(1, max(0, -(ax * dx + ay * dy) / len2)) : 0
            let offset = hypot(ax + dx * t, ay + dy * t)
            guard offset <= Self.snapRadius else { continue }
            let s = starts[i] + sqrt(len2) * t
            // 도로에서 떨어진 거리 + 직전 위치에서 달려야 했을 거리(뒤로 가면 두 배)를 함께 본다.
            // 겹치는 반대 방향 도로는 한참 돌아가야 닿으므로 밀려난다.
            var key = offset
            if let hint {
                let ahead = forward(from: hint, to: s)
                key += 0.25 * (ahead > length - Self.backwardTolerance ? 2 * (length - ahead) : ahead)
            }
            if best == nil || key < best!.key { best = (key, s) }
        }
        return best?.s
    }
}
