import SwiftUI

/// 시내버스 세 노선을 노선마다 따로 10초 간격으로 조회한다. 한 노선이 실패해도 다른 노선과 셔틀은 그대로다.
@MainActor final class CityBusService: ObservableObject {
    /// 지도 핀은 SwiftUI를 거치지 않고 onPositionsChange로 바로 옮긴다(셔틀과 같은 방식).
    private(set) var vehicles: [CityBusVehicle] = [] { didSet { onPositionsChange?() } }
    var onPositionsChange: (@MainActor () -> Void)?
    @Published private(set) var statuses: [(route: String, text: String)] = CityBusRoute.all.map { ($0.number, "실시간 위치 확인 중") }
    @Published private(set) var lastKnownIDs: Set<String> = []
    /// 관측 기록은 필터를 바꿔도 유지한다. 원래 수명(90초)이 지나면 저절로 사라진다.
    private var states = CityBusRoute.all.map(CityBusState.init)
    private var generation = UUID()
    /// 관측 위치 사이를 셔틀처럼 미끄러지듯 옮긴다. 원본은 차량마다 10~20초 간격으로 점프한다.
    private var observed: [CityBusVehicle] = []
    private var glides: [String: Glide] = [:]
    private var animation: Task<Void, Never>?
    /// 한 관측에서 다음 관측까지 이동하는 시간. 조회 간격과 같게 둬서 다음 위치가 올 즈음 도착한다.
    private static let glideSeconds = CityBusFeed.pollSeconds

    private static let httpDate: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT"); f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f
    }()

    func run() async {
        let runID = UUID()
        generation = runID
        publish()
        animation?.cancel()
        animation = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.generation == runID else { return }
                self.vehicles = self.gliding(at: ProcessInfo.processInfo.systemUptime)
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
        }
        await withTaskGroup(of: Void.self) { group in
            for index in states.indices { group.addTask { await self.poll(index, runID: runID) } }
        }
        if generation == runID {  // 지도에서 숨기기만 하고 기록은 남긴다
            animation?.cancel(); animation = nil
            observed = []; glides = [:]; vehicles = []
        }
    }

    private func poll(_ index: Int, runID: UUID) async {
        let route = states[index].route
        while !Task.isCancelled && generation == runID {
            let started = ProcessInfo.processInfo.systemUptime
            do {
                var request = URLRequest(url: route.endpoint)
                request.cachePolicy = .reloadIgnoringLocalCacheData
                request.timeoutInterval = 7
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                request.setValue("https://bus.go.kr/app/", forHTTPHeaderField: "Referer")
                let (data, response) = try await URLSession.shared.data(for: request)
                try Task.checkCancellation()
                guard generation == runID else { return }
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw URLError(.badServerResponse) }
                let receivedAt = ProcessInfo.processInfo.systemUptime
                // 기기 시계 대신 서버 시각을 기준으로 관측 나이를 잰다.
                let serverNow = http.value(forHTTPHeaderField: "Date").flatMap(Self.httpDate.date(from:)) ?? Date()
                let age = Double(http.value(forHTTPHeaderField: "Age") ?? "") ?? 0
                let snapshot = try CityBusFeed.parse(route: route, data: data, reference: serverNow.addingTimeInterval(max(0, age)), receivedAt: receivedAt)
                states[index].accept(snapshot)
            } catch {
                guard !Task.isCancelled, generation == runID else { return }
                states[index].fail()
            }
            publish()
            let delay = max(0, CityBusFeed.pollSeconds - (ProcessInfo.processInfo.systemUptime - started))
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
        }
    }

    private func publish() {
        let now = ProcessInfo.processInfo.systemUptime
        var all: [CityBusVehicle] = [], stale = Set<String>()
        for i in states.indices {
            for bus in states[i].positions(at: now) {
                all.append(bus)
                if states[i].isLastKnown(bus, at: now) { stale.insert(bus.id) }
            }
        }
        statuses = states.indices.map { (states[$0].route.number, states[$0].status(at: now)) }
        lastKnownIDs = stale
        // 새 관측이 오면 지금 화면에 있는 자리에서 새 자리로 출발한다. 노선 경로 위에 있으면 도로를 따라가고,
        // 경로를 벗어났으면 직선으로 잇는다. 300m 넘게 튀면(데이터 오류) 바로 옮긴다.
        let ids = Set(all.map(\.id))
        glides = glides.filter { ids.contains($0.key) }
        for bus in all {
            let path = CityBusPath.all[bus.route.number]
            guard let old = glides[bus.id] else {
                let s = path?.locate(bus.coordinate)
                let here = s.flatMap { path?.coordinate(at: $0) } ?? bus.coordinate
                glides[bus.id] = Glide(observed: bus.coordinate, from: here, to: here, start: now,
                                       along: s.map { (path!, $0, 0) })
                continue
            }
            guard old.observed != bus.coordinate else { continue }
            let here = old.position(at: now)
            if let path, let hereS = old.distance(at: now) ?? path.locate(here),
               let newS = path.locate(bus.coordinate, after: hereS), path.forward(from: hereS, to: newS) <= Self.maxGlideMeters {
                glides[bus.id] = Glide(observed: bus.coordinate, from: here, to: path.coordinate(at: newS), start: now,
                                       along: (path, hereS, path.forward(from: hereS, to: newS)))
            } else {
                let from = here.distance(to: bus.coordinate) > 300 ? bus.coordinate : here
                glides[bus.id] = Glide(observed: bus.coordinate, from: from, to: bus.coordinate, start: now, along: nil)
            }
        }
        observed = all
        vehicles = gliding(at: now)
    }

    /// 한 번에 도로를 따라 미끄러질 수 있는 최대 거리. 10초에 600m(시속 216km)를 넘으면 경로를 잘못 짚은 것으로 본다.
    private static let maxGlideMeters = 600.0

    private struct Glide {
        let observed: CampusCoordinate   // 원본 관측 좌표(새 관측인지 가리는 데만 쓴다)
        let from: CampusCoordinate
        let to: CampusCoordinate
        let start: Double
        let along: (path: CityBusPath, from: Double, distance: Double)?

        private func progress(at now: Double) -> Double { min(1, max(0, (now - start) / CityBusFeed.pollSeconds)) }
        func distance(at now: Double) -> Double? { along.map { $0.from + $0.distance * progress(at: now) } }
        func position(at now: Double) -> CampusCoordinate {
            if let along, let s = distance(at: now) { return along.path.coordinate(at: s) }
            let t = progress(at: now)
            return CampusCoordinate(latitude: from.latitude + (to.latitude - from.latitude) * t,
                                    longitude: from.longitude + (to.longitude - from.longitude) * t)
        }
    }

    private func gliding(at now: Double) -> [CityBusVehicle] {
        observed.map { bus in
            guard let glide = glides[bus.id] else { return bus }
            return CityBusVehicle(route: bus.route, vehicleID: bus.vehicleID, plate: bus.plate, direction: bus.direction,
                                  coordinate: glide.position(at: now), sourceDate: bus.sourceDate, observedAt: bus.observedAt)
        }
    }
}

/// 시내버스 마커를 눌렀을 때 보이는 차량 정보.
struct CityBusDetailCard: View {
    let vehicle: CityBusVehicle
    var onClose: () -> Void
    @EnvironmentObject var cityBus: CityBusService
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(vehicle.route.number).font(.headline.monospacedDigit()).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4).background(Color.cjCityBus, in: Capsule())
                Text("서울 시내버스").font(.headline)
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Color.cjSub).frame(width: 44, height: 44) }
                    .buttonStyle(.plain).accessibilityLabel("버스 정보 닫기")
            }
            if !vehicle.plate.isEmpty { Label(vehicle.plate, systemImage: "bus.fill").font(.subheadline) }
            if !vehicle.direction.isEmpty { Label("\(vehicle.direction) 방향", systemImage: "arrow.right").font(.subheadline) }
            TimelineView(.periodic(from: .now, by: 5)) { _ in
                let age = Int(vehicle.age(at: ProcessInfo.processInfo.systemUptime))
                Text((cityBus.lastKnownIDs.contains(vehicle.id) ? "마지막 확인 위치 · " : "") + "\(age)초 전 위치")
                    .font(.caption).foregroundStyle(Color.cjSub)
            }
            Text("서울시 버스 정보 지도 제공 위치예요. 90초가 지난 위치는 지도에서 숨겨요.").font(.caption).foregroundStyle(Color.cjSub)
        }
        .padding(16)
        .background(Color.cjSurface, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        .accessibilityIdentifier("city-bus.detail")
    }
}

/// 셔틀 시트에 붙는 노선별 시내버스 상태.
struct CityBusStatusList: View {
    @EnvironmentObject var cityBus: CityBusService
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("서울 시내버스").font(.subheadline.weight(.semibold)).foregroundStyle(Color.cjCityBus)
            ForEach(cityBus.statuses, id: \.route) { item in
                HStack(spacing: 8) {
                    Text(item.route).font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(Color.cjCityBus, in: Capsule())
                    Text(item.text).font(.caption).foregroundStyle(Color.cjSub)
                }
            }
        }
    }
}
