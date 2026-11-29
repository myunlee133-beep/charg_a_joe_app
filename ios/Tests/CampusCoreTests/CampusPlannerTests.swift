import XCTest
@testable import CampusCore

final class CampusPlannerTests: XCTestCase {
    private func course(_ start: Int, _ end: Int, day: Int = 3) -> CampusClass {
        .init(title: "등록 수업", weekday: day, startMinute: start, endMinute: end, buildingNumber: "64", room: "201")
    }
    func testInvalidAndOvernightClassesAreRejected() {
        XCTAssertFalse(course(600, 540).isValid)
        XCTAssertFalse(course(600, 600).isValid)
        XCTAssertFalse(course(-1, 60).isValid)
        XCTAssertFalse(course(600, 1500).isValid)
        XCTAssertTrue(course(1380, 1440).isValid)
    }
    func testConflictDetectionExcludesTheEditedClass() {
        let original = course(540, 600)
        XCTAssertFalse(CampusPlanning.conflicts(original, with: [original]))
        XCTAssertTrue(CampusPlanning.conflicts(course(570, 630), with: [original]))
        XCTAssertFalse(CampusPlanning.conflicts(course(600, 660), with: [original]))
    }
    func testPlannerDataRoundTripsWithoutBackendOrExampleRecords() throws {
        let empty = CampusPlannerData()
        XCTAssertTrue(empty.classes.isEmpty)
        let data = CampusPlannerData(classes: [course(540, 600)], favoriteBuildings: ["snu-80"])
        XCTAssertEqual(try JSONDecoder().decode(CampusPlannerData.self, from: JSONEncoder().encode(data)), data)
    }
    func testDataSavedWithRetiredVisitTasksStillLoadsClassesAndFavorites() throws {
        let legacy = #"{"classes":[],"tasks":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"도서 찾기","buildingID":"snu-80","location":"1층","due":0,"completed":false,"reminderEnabled":true}],"favoriteBuildings":["snu-80"]}"#
        let decoded = try JSONDecoder().decode(CampusPlannerData.self, from: Data(legacy.utf8))
        XCTAssertEqual(decoded.favoriteBuildings, ["snu-80"])
    }
    func testScheduleUsesSeoulTimeAndOnlyNextClassToday() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-24T03:00:00Z"))
        XCTAssertEqual(CampusPlanning.minute(of: date, calendar: CampusPlanning.calendar), 720)
        let classes = [course(540, 600), course(900, 960), course(780, 840, day: 4)]
        XCTAssertEqual(CampusPlanning.nextClass(classes, on: date, calendar: CampusPlanning.calendar)?.startMinute, 900)
    }
    func testPhotographsAndSpacesHaveRegisteredBuildingIdentities() throws {
        XCTAssertGreaterThan(CampusBuildingPhoto.all.count, 200)
        let numbers = Set(CampusBuildingCatalog.all.map(\.id))
        XCTAssertTrue(CampusBuildingPhoto.all.allSatisfy { numbers.contains($0.buildingID) && $0.remoteURL != nil })
        XCTAssertEqual(CampusBuildingPhoto.all.filter { $0.assetName != nil }.count, 12)
    }
}
