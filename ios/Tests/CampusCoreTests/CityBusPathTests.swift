import XCTest
@testable import CampusCore

final class CityBusPathTests: XCTestCase {
    // 약 100m × 100m 정사각형 고리. 위쪽 변(0→1)을 동쪽으로 간다.
    private let square = CityBusPath(points: [
        .init(latitude: 37.4600, longitude: 126.9500), .init(latitude: 37.4600, longitude: 126.9511),
        .init(latitude: 37.4591, longitude: 126.9511), .init(latitude: 37.4591, longitude: 126.9500)
    ])!

    func testCoordinateWrapsAroundLoop() {
        let edges = zip(square.points, square.points.dropFirst() + [square.points[0]]).map { $0.distance(to: $1) }
        XCTAssertEqual(square.length, edges.reduce(0, +), accuracy: 0.01)
        let a = square.coordinate(at: 10), b = square.coordinate(at: 10 + square.length)
        XCTAssertEqual(a.distance(to: b), 0, accuracy: 0.01)
        XCTAssertEqual(square.coordinate(at: square.length).distance(to: square.points[0]), 0, accuracy: 0.01)
    }

    func testLocateSnapsNearbyAndRejectsFar() {
        let nearTop = CampusCoordinate(latitude: 37.46005, longitude: 126.95055)   // 위쪽 변 가운데에서 5m 북쪽
        let s = square.locate(nearTop)!
        XCTAssertEqual(s, square.length / 8, accuracy: 3)
        XCTAssertNil(square.locate(CampusCoordinate(latitude: 37.4620, longitude: 126.9505)))  // 200m 밖
    }

    func testLocatePrefersPointAheadOfHint() {
        // 같은 도로를 오가는 경로: 동쪽으로 갔다가 같은 길로 돌아온다.
        let out = (0...10).map { CampusCoordinate(latitude: 37.46, longitude: 126.95 + Double($0) * 0.001) }   // 약 880m
        let path = CityBusPath(points: out + out.reversed().dropFirst())!
        let mid = CampusCoordinate(latitude: 37.46, longitude: 126.955)
        let onReturn = path.locate(mid, after: path.length / 2 + 5)!   // 회차 직후라면 돌아오는 쪽으로 잡는다
        XCTAssertGreaterThan(onReturn, path.length / 2)
        let onOut = path.locate(mid, after: 100)!
        XCTAssertLessThan(onOut, path.length / 2)
    }

    func testBundledPathsLoad() throws {
        for number in ["5511", "5516", "5513"] {
            let path = try XCTUnwrap(CityBusPath.all[number], number)
            XCTAssertGreaterThan(path.length, 10_000, number)
            // 경로 위 아무 점이나 되돌려 찾으면 같은 자리가 나와야 한다.
            let s = path.length / 3, point = path.coordinate(at: s)
            let found = try XCTUnwrap(path.locate(point, after: s - 20), number)
            XCTAssertEqual(path.coordinate(at: found).distance(to: point), 0, accuracy: 1, number)
        }
    }
}
