import Foundation

/// 식당 탭에서만 쓰는 메뉴 노출 규칙. 공유 식단 데이터와 지도·건물 화면은 그대로 둔다.
enum DiningMenuPolicy {
    /// 메뉴는 숨기고 위치·운영시간만 안내하는 건물(버거운버거·220동식당·공대간이식당).
    static let menuHiddenBuildings: Set<String> = ["101동", "220동", "30-2동"]
    private static let hiddenUnitPrefixes = ["버거운버거", "220동식당", "공대간이식당"]

    static func hidesMenus(building: String?) -> Bool { building.map(menuHiddenBuildings.contains) ?? false }

    /// 식당 탭에 보여 줄 메뉴인지.
    /// - 두레미담은 셀프코너만. 수집 데이터에서 `<주문식 메뉴>` 제목이 빠져 개별 가격이 붙은
    ///   주문식 요리도 셀프코너 이름으로 들어오는데, 셀프코너 반찬은 가격이 없다.
    static func shows(unit: String, name: String, priceWon: Int?) -> Bool {
        guard name.unicodeScalars.contains(where: { CharacterSet.letters.union(.decimalDigits).contains($0) }) else { return false }
        let unit = unit.filter { !$0.isWhitespace }
        if hiddenUnitPrefixes.contains(where: unit.hasPrefix) { return false }
        if unit.hasPrefix("두레미담") {
            guard unit.contains("셀프") else { return false }
            if priceWon != nil && !name.contains("셀프") && !name.contains("뷔페") { return false }
        }
        return true
    }
}
