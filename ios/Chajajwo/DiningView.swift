import SwiftUI

/// 식당 모아보기: 날짜·끼니별 공개 메뉴를 식당마다 전부 펼쳐 보여 준다. "순서 편집"에서 손잡이를 끌어 순서를 바꾼다.
struct DiningView: View {
    @EnvironmentObject var store: Store
    @State private var date = Date()
    @State private var meal = DiningMeal.lunch
    @AppStorage("cj_dining_order") private var savedOrder = ""
    @AppStorage("cj_dining_collapsed") private var savedCollapsed = ""   // 접어 둔 카드 id, "|"로 구분
    @State private var editingOrder = false

    /// 식당 카드 하나. 75-1동은 두레미담·3식당·푸드코트를 따로 나눈다.
    private struct Row: Identifiable {
        let id: String
        let title: String
        let place: Place
        let hours: String
        var note: (String, String)? = nil   // 메뉴 위에 붙는 대표 가격(두레미담 뷔페)
        let dishes: [DiningData.Menu]
        let stallPrefix: String              // 매장 소제목에서 뺄 앞부분
    }

    private func rows() -> [Row] {
        Place.all.filter { $0.type == .food }.flatMap { place -> [Row] in
            let dishes = store.dining.tabMenus(for: place, on: date, meal: meal)
            guard place.building == "75-1동" else {
                let hours = store.dining.hours(for: place, on: date, meal: meal)
                return [Row(id: place.id, title: place.name, place: place, hours: hours, dishes: dishes, stallPrefix: "")]
            }
            func part(_ key: String, _ title: String, prefix: String, foodCourt: Bool = false, note: (String, String)? = nil) -> Row {
                Row(id: place.id + "#" + key, title: title, place: place,
                    hours: store.dining.hours(for: place, on: date, meal: meal, foodCourt: foodCourt, unitPrefix: foodCourt ? nil : prefix),
                    note: note,
                    dishes: dishes.filter { foodCourt ? DiningData.isFoodCourt($0.unit) : $0.unit.hasPrefix(prefix) },
                    stallPrefix: prefix)
            }
            return [part("duremidam", "두레미담", prefix: "두레미담", note: ("뷔페식", "7,700원")),
                    part("3", "3식당", prefix: "3식당"),
                    part("foodcourt", "푸드코트", prefix: "", foodCourt: true)]
        }
        .sorted { lhs, rhs in
            if lhs.dishes.isEmpty != rhs.dishes.isEmpty { return !lhs.dishes.isEmpty }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        .sorted { orderIndex($0.id) < orderIndex($1.id) }  // 안정 정렬: 사용자가 끌어 놓은 순서가 먼저
    }

    private var collapsed: Set<String> { Set(savedCollapsed.split(separator: "|").map(String.init)) }
    private func toggleCollapsed(_ id: String) {
        var ids = collapsed
        if !ids.insert(id).inserted { ids.remove(id) }
        withAnimation(.snappy) { savedCollapsed = ids.sorted().joined(separator: "|") }
    }

    private var order: [String] { savedOrder.split(separator: "|").map(String.init) }
    private func orderIndex(_ id: String) -> Int { order.firstIndex(of: id) ?? Int.max }

    /// 순서 편집 시트: 시스템 목록의 손잡이로 끌어 옮기고, 지금 보이는 순서 전체를 저장한다.
    private var orderEditor: some View {
        let rows = self.rows()
        return NavigationStack {
            List {
                ForEach(rows) { Text($0.title) }
                    .onMove { from, to in
                        var ids = rows.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        savedOrder = ids.joined(separator: "|")
                    }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("식당 순서").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("완료") { editingOrder = false } } }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    dateStrip
                    mealPicker.padding(.horizontal, 16)
                    let rows = self.rows()
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(meal.title) 메뉴").font(.uiHeadline).accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button("순서 편집") { editingOrder = true }
                            .font(.uiSubSemibold).foregroundStyle(Theme.brand)
                            .accessibilityIdentifier("dining.reorder")
                    }
                    .padding(.horizontal, 20).padding(.top, 6)
                    VStack(spacing: 14) {
                        ForEach(rows) { row in
                            restaurantCard(row)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 24)
                .containerRelativeFrame(.horizontal)   // 내용이 화면보다 넓어져 옆으로 밀리지 않게 폭을 화면에 고정
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            // 하단 탭 바가 목록 위에 겹쳐서 마지막 식당이 가려지지 않게 탭 바 높이만큼 더 내린다.
            .contentMargins(.bottom, 72, for: .scrollContent)
            .background(Theme.bgSecondary)
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $editingOrder) { orderEditor }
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

    private var mealPicker: some View {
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
    }

    private func restaurantCard(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 0) {
                let folded = collapsed.contains(row.id)
                Button { toggleCollapsed(row.id) } label: {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title).font(.uiHeadline).foregroundStyle(Theme.fgPrimary)
                            Text(row.place.building + (row.hours == DiningData.updateNeeded ? "" : " · " + row.hours.replacingOccurrences(of: "-", with: "–")))
                                .font(.footnote).foregroundStyle(Theme.fgSecondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Theme.fgSecondary)
                            .rotationEffect(.degrees(folded ? -90 : 0)).frame(width: 28, height: 44)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(row.title + (folded ? ", 접힘" : ", 펼쳐짐"))
                .accessibilityHint(folded ? "메뉴 펼치기" : "메뉴 접기")
                Button {
                    store.tab = .home; store.homeFilter = .all; store.filter = nil; store.select(row.place.id)
                } label: {
                    Image(systemName: "arrow.triangle.turn.up.right.diamond")
                        .font(.system(size: 20)).foregroundStyle(Theme.brand)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(row.title + " 지도에서 길 찾기")
            }
            if collapsed.contains(row.id) {
            } else if row.dishes.isEmpty {
                Text("등록된 \(meal.title) 메뉴가 없어요").font(.subheadline).foregroundStyle(Color.cjSub)
            } else {
                if let note = row.note {
                    DishLine(name: note.0, price: note.1).fontWeight(.semibold)
                }
                // 같은 매장 메뉴를 처음 나온 순서대로 모은다(원본은 매장이 섞여 온다).
                let units = row.dishes.map(\.unit).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                let dishes = units.flatMap { unit in row.dishes.filter { $0.unit == unit } }
                ForEach(Array(dishes.enumerated()), id: \.offset) { index, dish in
                    if units.count > 1 && (index == 0 || dishes[index - 1].unit != dish.unit) {
                        Text(DiningData.stallName(dish.unit).dropFirst(row.stallPrefix.count).trimmingCharacters(in: .whitespaces))
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.brand)
                            .padding(.top, index == 0 ? 0 : 6)
                    }
                    DishLine(name: dish.name, price: dish.priceWon.map { "\($0.formatted())원" })
                }
            }
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 14)
        .padding(.trailing, 10)
        .background(Theme.bgPrimary, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityIdentifier("dining.row.\(row.id)")
    }
}

/// 메뉴 이름과 가격을 오른쪽 정렬로 맞춘 한 줄. 가격을 모르면 비워 둔다.
private struct DishLine: View {
    let name: String
    let price: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).font(.subheadline).foregroundStyle(Theme.fgPrimary).frame(maxWidth: .infinity, alignment: .leading)
            if let price {
                Text(price).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.fgSecondary).fixedSize()
            }
        }
    }
}
