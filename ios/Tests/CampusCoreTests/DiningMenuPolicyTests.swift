import XCTest
@testable import CampusCore

final class DiningMenuPolicyTests: XCTestCase {
    func testHiddenRestaurantsExposeNoMenus() {
        for building in ["101동", "220동", "30-2동"] { XCTAssertTrue(DiningMenuPolicy.hidesMenus(building: building)) }
        XCTAssertFalse(DiningMenuPolicy.hidesMenus(building: "63동"))
        XCTAssertFalse(DiningMenuPolicy.hidesMenus(building: nil))
        XCTAssertFalse(DiningMenuPolicy.shows(unit: "220동식당 경성 돈카츠", name: "등심돈카츠", priceWon: 8000))
        XCTAssertFalse(DiningMenuPolicy.shows(unit: "버거운버거", name: "치즈버거", priceWon: 6000))
        XCTAssertFalse(DiningMenuPolicy.shows(unit: "공대간이식당", name: "라면", priceWon: nil))
    }
    func testDureKeepsOnlySelfCornerAndDropsPricedOrderDishes() {
        XCTAssertTrue(DiningMenuPolicy.shows(unit: "두레미담 셀프코너", name: "그린샐러드", priceWon: nil))
        XCTAssertFalse(DiningMenuPolicy.shows(unit: "두레미담 셀프코너", name: "고등어 소금구이", priceWon: 14000))
        XCTAssertFalse(DiningMenuPolicy.shows(unit: "두레미담 식당", name: "소갈비탕", priceWon: nil))
        XCTAssertTrue(DiningMenuPolicy.shows(unit: "두레미담 셀프코너", name: "셀프 뷔페", priceWon: 9000))
    }
    func testOtherRestaurantsAreUnaffectedAndBlankRowsDropped() {
        XCTAssertTrue(DiningMenuPolicy.shows(unit: "학생회관식당", name: "제육덮밥", priceWon: 5500))
        XCTAssertTrue(DiningMenuPolicy.shows(unit: "4층 푸드코드 토끼정", name: "카레", priceWon: nil))
        for blank in [":", " ", "*"] { XCTAssertFalse(DiningMenuPolicy.shows(unit: "자하연식당", name: blank, priceWon: nil)) }
    }
}
