import XCTest
@testable import CampusCore

final class CityBusTests: XCTestCase {
    private let route = CityBusRoute.all[0]  // 5511
    private let seoul = TimeZone(identifier: "Asia/Seoul")!

    private func date(_ text: String) -> Date {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = seoul; f.dateFormat = "yyyyMMddHHmmss"
        return f.date(from: text)!
    }
    private func body(timestamp: String = "2026-11-29T15:39:57.803", code: Any = 0, rows: [[String: Any]]) -> Data {
        try! JSONSerialization.data(withJSONObject: ["ResponseVO": ["code": code, "timestamp": timestamp, "data": ["resultList": rows]]])
    }
    private func row(id: Any = 120004175, rt: Any = 100100250, lat: Double = 37.454645, lng: Double = 126.949904,
                     tm: String = "20261129153941", running: String = "1") -> [String: Any] {
        ["rtId": rt, "vehId": id, "posY": lat, "posX": lng, "dataTm": tm, "isrunyn": running, "plainNo": "서울74사4688", "adirection": "중앙대학교"]
    }

    func testParsesLivePositionsWithNumericFields() throws {
        let snap = try CityBusFeed.parse(route: route, data: body(rows: [row()]), reference: date("20261129153958"), receivedAt: 1000)
        XCTAssertEqual(snap.vehicles.count, 1)
        let bus = snap.vehicles[0]
        XCTAssertEqual(bus.id, "5511:120004175"); XCTAssertEqual(bus.plate, "서울74사4688"); XCTAssertEqual(bus.direction, "중앙대학교")
        XCTAssertEqual(bus.age(at: 1000), 17, accuracy: 0.01)
    }
    func testRejectsOtherRoutesInactiveBadCoordinatesAndDuplicates() throws {
        let rows = [row(), row(id: 2, rt: 100100253), row(id: 3, running: "0"), row(id: 4, lat: 0), row(id: "x1"), row(), row(id: 5, tm: "garbage")]
        let snap = try CityBusFeed.parse(route: route, data: body(rows: rows), reference: date("20261129153958"), receivedAt: 0)
        XCTAssertEqual(snap.vehicles.map(\.vehicleID), ["120004175"])
    }
    func testExpiredOrErrorResponsesThrow() {
        XCTAssertThrowsError(try CityBusFeed.parse(route: route, data: body(rows: [row()]), reference: date("20261129154200"), receivedAt: 0))
        XCTAssertThrowsError(try CityBusFeed.parse(route: route, data: body(code: 1, rows: []), reference: date("20261129153958"), receivedAt: 0))
        XCTAssertThrowsError(try CityBusFeed.parse(route: route, data: Data("{}".utf8), reference: Date(), receivedAt: 0))
        // Rows existed but none were current: an error, not "no buses".
        XCTAssertThrowsError(try CityBusFeed.parse(route: route, data: body(rows: [row(tm: "20261129150000")]), reference: date("20261129153958"), receivedAt: 0))
    }
    func testEmptyListIsNotAnError() throws {
        let snap = try CityBusFeed.parse(route: route, data: body(rows: []), reference: date("20261129153958"), receivedAt: 0)
        XCTAssertTrue(snap.vehicles.isEmpty)
    }
    func testStateExpiresAfterNinetySecondsAndIgnoresReplays() throws {
        var state = CityBusState(route: route)
        let snap = try CityBusFeed.parse(route: route, data: body(rows: [row()]), reference: date("20261129153958"), receivedAt: 100)
        XCTAssertTrue(state.accept(snap))
        XCTAssertFalse(state.accept(snap))  // same response timestamp replayed
        XCTAssertEqual(state.positions(at: 110).count, 1)
        XCTAssertEqual(state.status(at: 110), "1대 · 실시간 위치")
        state.fail()
        XCTAssertEqual(state.status(at: 110), "1대 · 갱신 지연 · 마지막 확인 위치")
        XCTAssertTrue(state.positions(at: 100 - 17 + 90).isEmpty)
        XCTAssertEqual(state.status(at: 200), "위치를 불러오지 못했어요 · 재연결 중")
    }
    func testImplausibleJumpIsRejected() throws {
        var state = CityBusState(route: route)
        state.accept(try CityBusFeed.parse(route: route, data: body(rows: [row()]), reference: date("20261129153958"), receivedAt: 0))
        let far = body(timestamp: "2026-11-29T15:40:17.000", rows: [row(lat: 37.55, tm: "20261129154001")])
        state.accept(try CityBusFeed.parse(route: route, data: far, reference: date("20261129154018"), receivedAt: 20))
        XCTAssertEqual(state.positions(at: 20).first?.coordinate.latitude, 37.454645)
    }
}
