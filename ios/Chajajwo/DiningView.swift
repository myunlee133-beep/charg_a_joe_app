import SwiftUI

/// 식당 모아보기: 날짜·끼니별 공개 메뉴를 한 목록에서 비교하고, 식당을 누르면 그날 전체 메뉴를 본다.
struct DiningView: View {
    @EnvironmentObject var store: Store
    @State private var date = Date()
    @State private var meal = DiningMeal.lunch
    @State private var query = ""
    @State private var onlyOpen = false
    @State private var onlyFavorites = false
    @State private var priceLimit = 0
    @State private var detail: Place?
    @AppStorage("cj_favorite_restaurants") private var savedFavorites = ""

    private var favorites: Set<String> { Set(savedFavorites.split(separator: "|").map(String.init)) }
    private var isToday: Bool { DiningData.calendar.isDateInToday(date) }
    private var filtered: Bool { onlyOpen || onlyFavorites || priceLimit > 0 || !query.isEmpty }

    /// 식당마다 메뉴를 한 번만 계산해 필터·정렬·목록이 같이 쓴다.
    private struct Row: Identifiable {
        let place: Place
        let dishes: [DiningData.Menu]
        let menusHidden: Bool
        var id: String { place.id }
    }

    private var rows: [Row] {
        let search = query.trimmingCharacters(in: .whitespaces)
        return Place.all.compactMap { place -> Row? in
            guard place.type == .food else { return nil }
            if onlyFavorites && !favorites.contains(place.id) { return nil }
            if onlyOpen && !store.dining.status(for: place, at: Date()).isOpen { return nil }
            let hidden = DiningMenuPolicy.hidesMenus(building: place.building)
            let dishes = store.dining.tabMenus(for: place, on: date, meal: meal)
                .filter { priceLimit == 0 || ($0.priceWon.map { $0 <= priceLimit } ?? false) }
            if priceLimit > 0 && dishes.isEmpty { return nil }
            guard search.isEmpty || place.name.localizedCaseInsensitiveContains(search)
                || dishes.contains(where: { ($0.name + $0.unit).localizedCaseInsensitiveContains(search) }) else { return nil }
            return Row(place: place, dishes: dishes, menusHidden: hidden)
        }.sorted { lhs, rhs in
            if lhs.dishes.isEmpty != rhs.dishes.isEmpty { return !lhs.dishes.isEmpty }
            if lhs.menusHidden != rhs.menusHidden { return !lhs.menusHidden }
            return lhs.place.name.localizedStandardCompare(rhs.place.name) == .orderedAscending
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    controls
                    let rows = self.rows
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(meal.title) 메뉴").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text("식당 \(rows.count)곳").font(.footnote).foregroundStyle(Color.cjSub)
                    }
                    .padding(.top, 22).padding(.bottom, 6)
                    if rows.isEmpty {
                        ContentUnavailableView {
                            Label("조건에 맞는 식당이 없어요", systemImage: "fork.knife")
                        } description: { Text("검색어나 필터를 바꿔보세요.") } actions: {
                            Button("검색·필터 초기화") { resetFilters() }
                        }
                    }
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { Divider() }
                        restaurantRow(row)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemBackground))
            .navigationTitle("식당")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { store.tab = .home; store.homeFilter = .all } label: { Label("지도", systemImage: "chevron.left") }
                        .font(.subheadline.weight(.semibold))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { CafeDirectoryView() } label: { Label("카페", systemImage: "cup.and.saucer") }
                        .accessibilityIdentifier("dining.cafes")
                }
            }
            .sheet(item: $detail) { place in
                RestaurantMenuSheet(place: place, date: date) {
                    detail = nil
                    store.tab = .home; store.homeFilter = .all; store.filter = nil; store.select(place.id)
                }
                .environmentObject(store)
            }
            .onChange(of: date) { _, _ in if !isToday { onlyOpen = false } }
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                DatePicker("날짜 선택", selection: $date, in: DiningData.showableRange, displayedComponents: .date)
                    .labelsHidden().datePickerStyle(.compact).environment(\.locale, Locale(identifier: "ko_KR"))
                    .accessibilityIdentifier("dining.date")
                if !isToday {
                    Button("오늘") { date = Date() }.font(.subheadline.weight(.semibold)).foregroundStyle(Color.cjOrangeText)
                }
                Spacer(minLength: 4)
                ForEach(DiningMeal.allCases, id: \.rawValue) { option in
                    Button { meal = option } label: {
                        Text(option.title).font(.subheadline.weight(.bold))
                            .foregroundStyle(meal == option ? Color.white : Color.cjSub)
                            .padding(.horizontal, 14).frame(minHeight: 40)
                            .background(meal == option ? Color.cjOrangeText : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(meal == option ? .isSelected : [])
                    .accessibilityIdentifier("dining.meal.\(option.rawValue)")
                }
            }
            .padding(5).background(Color.cjInset, in: RoundedRectangle(cornerRadius: 16))

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.cjSub)
                TextField("식당이나 메뉴 검색", text: $query).submitLabel(.search)
                    .accessibilityLabel("식당이나 메뉴 검색")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(Color.cjSub).accessibilityLabel("검색 지우기")
                }
            }
            .padding(.horizontal, 12).frame(height: 44)
            .background(Color.cjInset, in: RoundedRectangle(cornerRadius: 12))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    filterButton("전체", symbol: nil, selected: !onlyOpen && !onlyFavorites && priceLimit == 0) { resetFilters(keepQuery: true) }
                    filterButton("즐겨찾기", symbol: "star", selected: onlyFavorites) { onlyFavorites.toggle() }
                    Menu {
                        Picker("메뉴 가격", selection: $priceLimit) {
                            Text("모든 가격").tag(0)
                            Text("6,000원 이하").tag(6000)
                            Text("8,000원 이하").tag(8000)
                        }
                    } label: {
                        Label(priceLimit == 0 ? "가격" : "\(priceLimit.formatted())원 이하", systemImage: "chevron.down")
                            .font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(height: 40)
                            .foregroundStyle(priceLimit == 0 ? Color.primary : Color.white)
                            .background(priceLimit == 0 ? Color.cjInset : Color.cjOrangeText, in: Capsule())
                    }
                    filterButton("지금 운영 중", symbol: "clock", selected: onlyOpen) { onlyOpen.toggle() }
                        .disabled(!isToday).opacity(isToday ? 1 : 0.45)
                }
            }
        }
        .padding(.top, 8)
    }

    private func restaurantRow(_ row: Row) -> some View {
        let place = row.place
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 4) {
                Button { detail = place } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(place.name).font(.title3.weight(.bold)).foregroundStyle(.primary)
                        Text(place.building + " · " + store.dining.hours(for: place, on: date, meal: meal).replacingOccurrences(of: "-", with: "–"))
                            .font(.footnote).foregroundStyle(Color.cjSub).fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain)
                Button { toggleFavorite(place.id) } label: {
                    Image(systemName: favorites.contains(place.id) ? "star.fill" : "star")
                        .font(.system(size: 20)).foregroundStyle(favorites.contains(place.id) ? Color.cjOrangeText : Color.cjSub)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(place.name + (favorites.contains(place.id) ? " 즐겨찾기 해제" : " 즐겨찾기 추가"))
                Button { detail = place } label: {
                    Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Color.cjSub)
                        .frame(width: 32, height: 44)
                }
                .buttonStyle(.plain).accessibilityLabel(place.name + " 전체 메뉴")
            }
            Button { detail = place } label: {
                VStack(alignment: .leading, spacing: 8) {
                    if row.menusHidden {
                        Text("위치와 운영시간만 안내해요").font(.subheadline).foregroundStyle(Color.cjSub)
                    } else if row.dishes.isEmpty {
                        Text("등록된 \(meal.title) 메뉴가 없어요").font(.subheadline).foregroundStyle(Color.cjSub)
                    } else {
                        ForEach(Array(row.dishes.prefix(2).enumerated()), id: \.offset) { _, dish in DishLine(dish: dish) }
                        if row.dishes.count > 2 {
                            Text("메뉴 \(row.dishes.count - 2)개 더보기").font(.footnote).foregroundStyle(Color.cjSub)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("dining.row.\(place.id)")
        }
        .padding(.vertical, 16)
    }

    private func resetFilters(keepQuery: Bool = false) {
        onlyOpen = false; onlyFavorites = false; priceLimit = 0
        if !keepQuery { query = "" }
    }

    private func toggleFavorite(_ id: String) {
        var updated = favorites
        if updated.contains(id) { updated.remove(id) } else { updated.insert(id) }
        savedFavorites = updated.sorted().joined(separator: "|")
    }

    private func filterButton(_ title: String, symbol: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14).frame(height: 40)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .background(selected ? Color.cjOrangeText : Color.cjInset, in: Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 메뉴 이름과 가격을 오른쪽 정렬로 맞춘 한 줄.
private struct DishLine: View {
    let dish: DiningData.Menu
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(dish.name).font(.body).frame(maxWidth: .infinity, alignment: .leading)
            Text(dish.priceWon.map { "\($0.formatted())원" } ?? "가격 미공개")
                .font(dish.priceWon == nil ? .body : .body.weight(.semibold).monospacedDigit())
                .foregroundStyle(dish.priceWon == nil ? Color.cjSub : Color.primary)
                .fixedSize()
        }
    }
}

/// 한 식당의 그날 아침·점심·저녁 전체 메뉴.
private struct RestaurantMenuSheet: View {
    let place: Place
    let date: Date
    var onMap: () -> Void
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text(DiningData.dateTitle(date) + " · " + place.building).font(.subheadline).foregroundStyle(Color.cjSub)
                    ForEach(DiningMeal.allCases, id: \.rawValue) { meal in
                        let dishes = store.dining.tabMenus(for: place, on: date, meal: meal)
                        let hours = store.dining.hours(for: place, on: date, meal: meal).replacingOccurrences(of: "-", with: "–")
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(meal.title) · \(hours)").font(.headline)
                            if DiningMenuPolicy.hidesMenus(building: place.building) {
                                Text("위치와 운영시간만 안내해요").font(.subheadline).foregroundStyle(Color.cjSub)
                            } else if dishes.isEmpty {
                                Text("등록된 메뉴가 없어요").font(.subheadline).foregroundStyle(Color.cjSub)
                            } else {
                                ForEach(Array(dishes.enumerated()), id: \.offset) { index, dish in
                                    if index == 0 || dishes[index - 1].unit != dish.unit {
                                        Text(DiningData.stallName(dish.unit) + (DiningData.isFoodCourt(dish.unit) ? " · 상시 메뉴" : ""))
                                            .font(.caption.weight(.semibold)).foregroundStyle(Color.cjSub)
                                            .padding(.top, index == 0 ? 2 : 8)
                                    }
                                    DishLine(dish: dish)
                                }
                            }
                        }
                    }
                    Text("공휴일과 임시 휴무는 매장 안내를 확인하세요.").font(.caption).foregroundStyle(Color.cjSub)
                }
                .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(place.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("닫기") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onMap) { Label("지도에서 보기", systemImage: "map") }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
