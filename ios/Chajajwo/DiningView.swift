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
                VStack(alignment: .leading, spacing: 12) {
                    header
                    dateStrip
                    controls.padding(.horizontal, 16)
                    let rows = self.rows
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(meal.title) 메뉴").font(.uiHeadline).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Text("식당 \(rows.count)곳").font(.footnote).foregroundStyle(Theme.fgSecondary)
                    }
                    .padding(.horizontal, 20).padding(.top, 6)
                    if rows.isEmpty {
                        ContentUnavailableView {
                            Label("조건에 맞는 식당이 없어요", systemImage: "fork.knife")
                        } description: { Text("검색어나 필터를 바꿔보세요.") } actions: {
                            Button("검색·필터 초기화") { resetFilters() }
                        }
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 { Divider().overlay(Theme.line).padding(.leading, 16) }
                                restaurantRow(row)
                            }
                        }
                        .background(Theme.bgPrimary, in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Theme.bgSecondary)
            .toolbar(.hidden, for: .navigationBar)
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

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            Text("식당").font(.largeTitle.bold()).foregroundStyle(Theme.fgPrimary).accessibilityAddTraits(.isHeader)
            Spacer()
            NavigationLink { CafeDirectoryView() } label: {
                Label("교내 카페", systemImage: "cup.and.saucer").font(.uiSubSemibold)
                    .foregroundStyle(Theme.brand)
                    .padding(.horizontal, 14).frame(height: 36)
                    .background(Theme.brandSurface, in: Capsule())
                    .padding(.vertical, 4).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("dining.cafes")
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }

    /// 날짜 띠: 공개 범위(과거 30일 ~ 앞으로 14일)를 하루씩 넘긴다. 처음엔 고른 날이 보이게 스크롤.
    private var dateStrip: some View {
        let calendar = DiningData.calendar
        let range = DiningData.showableRange
        let days = stride(from: 0, through: calendar.dateComponents([.day], from: range.lowerBound, to: range.upperBound).day ?? 0, by: 1)
            .compactMap { calendar.date(byAdding: .day, value: $0, to: range.lowerBound) }
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(days, id: \.self) { day in
                        let selected = calendar.isDate(day, inSameDayAs: date)
                        let today = calendar.isDateInToday(day)
                        Button { date = day } label: {
                            VStack(spacing: 2) {
                                Text(today ? "오늘" : day.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "ko_KR"))))
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(selected ? Color.white : Theme.fgSecondary)
                                Text("\(calendar.component(.day, from: day))").font(.title3.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(selected ? Color.white : Theme.fgPrimary)
                            }
                            .frame(width: 46, height: 58)
                            .background(selected ? Theme.brand : .clear, in: RoundedRectangle(cornerRadius: 14))
                            .contentShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .id(calendar.startOfDay(for: day))
                        .accessibilityLabel(DiningData.dateTitle(day) + (today ? ", 오늘" : ""))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 12)
            }
            .onAppear { proxy.scrollTo(calendar.startOfDay(for: date), anchor: .center) }
            .accessibilityIdentifier("dining.date")
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(DiningMeal.allCases, id: \.rawValue) { option in
                    Button { meal = option } label: {
                        Text(option.title).font(meal == option ? .uiSubSemibold : .uiSubMedium)
                            .foregroundStyle(Theme.fgPrimary)
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background {
                                if meal == option {
                                    RoundedRectangle(cornerRadius: 7).fill(Theme.bgPrimary)
                                        .shadow(color: .black.opacity(0.12), radius: 4, y: 3)
                                }
                            }
                            .padding(.vertical, 6).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(meal == option ? .isSelected : [])
                    .accessibilityIdentifier("dining.meal.\(option.rawValue)")
                }
            }
            .padding(.horizontal, 2)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 9).inset(by: 4))

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.cjSub)
                TextField("식당이나 메뉴 검색", text: $query).submitLabel(.search)
                    .accessibilityLabel("식당이나 메뉴 검색")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .foregroundStyle(Color.cjSub).accessibilityLabel("검색 지우기")
                }
            }
            .font(.uiBody)
            .padding(.horizontal, 10).frame(height: 44)
            .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12))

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
                            .font(.uiSubSemibold).padding(.horizontal, 14).frame(minHeight: 36)
                            .foregroundStyle(priceLimit == 0 ? Theme.fgPrimary : Color.white)
                            .background(priceLimit == 0 ? Theme.bgPrimary : Theme.brand, in: Capsule())
                            .overlay { if priceLimit == 0 { Capsule().strokeBorder(Theme.line) } }
                            .padding(.vertical, 4).contentShape(Rectangle())
                    }
                    filterButton("지금 운영 중", symbol: "clock", selected: onlyOpen) { onlyOpen.toggle() }
                        .disabled(!isToday).opacity(isToday ? 1 : 0.45)
                }
            }
        }
    }

    private func restaurantRow(_ row: Row) -> some View {
        let place = row.place
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 0) {
                Button { detail = place } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.name).font(.uiHeadline).foregroundStyle(Theme.fgPrimary)
                        Text(place.building + " · " + store.dining.hours(for: place, on: date, meal: meal).replacingOccurrences(of: "-", with: "–"))
                            .font(.footnote).foregroundStyle(Theme.fgSecondary).fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain)
                Button { toggleFavorite(place.id) } label: {
                    Image(systemName: favorites.contains(place.id) ? "star.fill" : "star")
                        .font(.system(size: 18)).foregroundStyle(favorites.contains(place.id) ? Theme.acorn : Theme.fgSecondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(place.name + (favorites.contains(place.id) ? " 즐겨찾기 해제" : " 즐겨찾기 추가"))
                Button { detail = place } label: {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.lineStrong)
                        .frame(width: 28, height: 44)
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
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 12)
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
            .font(.uiSubSemibold)
            .padding(.horizontal, 14).frame(minHeight: 36)
            .foregroundStyle(selected ? Color.white : Theme.fgPrimary)
            .background(selected ? Theme.brand : Theme.bgPrimary, in: Capsule())
            .overlay { if !selected { Capsule().strokeBorder(Theme.line) } }
            .padding(.vertical, 4).contentShape(Rectangle())  // 36pt chip, 44pt hit area
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 메뉴 이름과 가격을 오른쪽 정렬로 맞춘 한 줄.
private struct DishLine: View {
    let dish: DiningData.Menu
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(dish.name).font(.subheadline).foregroundStyle(Theme.fgPrimary).frame(maxWidth: .infinity, alignment: .leading)
            Text(dish.priceWon.map { "\($0.formatted())원" } ?? "가격 미공개")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Theme.fgSecondary)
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
