import SwiftUI

struct CampusTimetableView: View {
    @EnvironmentObject private var planner: CampusPlannerStore
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                    if planner.data.classes.isEmpty {
                        BuildingEmptyCard(symbol: "calendar.badge.plus", title: "내 수업을 추가해 보세요", text: "주간 시간표와 다음 수업까지의 동선을 확인할 수 있어요.")
                        NavigationLink { CampusClassEditorView() } label: {
                            Label("첫 수업 추가", systemImage: "plus").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                                .background(BuildingDesign.green, in: Capsule()).foregroundStyle(.white)
                        }
                    } else {
                        CampusWeekGrid(classes: planner.data.classes)
                    }
                    ForEach(planner.data.classes.sorted { ($0.weekday, $0.startMinute) < ($1.weekday, $1.startMinute) }) { item in
                        NavigationLink { CampusClassEditorView(item: item) } label: {
                            BuildingSurface {
                                HStack(spacing: 12) {
                                    RoundedRectangle(cornerRadius: 3).fill(CampusWeekGrid.colors[max(0, item.colorIndex) % 5]).frame(width: 5)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(item.title).font(.headline).foregroundStyle(.primary)
                                        Text("\(CampusWeekGrid.dayName(item.weekday)) · \(CampusPlanning.time(item.startMinute))–\(CampusPlanning.time(item.endMinute))")
                                            .font(.subheadline).foregroundStyle(.secondary)
                                        if !item.buildingNumber.isEmpty { Text("\(item.buildingNumber)동 \(item.room)").font(.caption).foregroundStyle(.secondary) }
                                    }
                                    Spacer(); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                Text("서울 시간 기준 · 직접 등록한 일정만 사용하며 이 기기에 저장돼요.").font(.caption).foregroundStyle(.secondary)
            }.padding(18)
        }.background(BuildingDesign.canvas).navigationTitle("내 시간표").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink { CampusClassEditorView() } label: { Label("수업 추가", systemImage: "plus") }.accessibilityIdentifier("planner.add-class")
                }
            }
    }
}

struct CampusWeekGrid: View {
    let classes: [CampusClass]
    @Environment(\.dynamicTypeSize) private var typeSize
    static let colors: [Color] = [Color(hex: 0xdce8ff), Color(hex: 0xffedbc), Color(hex: 0xcdebe1), Color(hex: 0xe6ddfa), Color(hex: 0xffdcbf)]
    static func dayName(_ weekday: Int) -> String { ["일", "월", "화", "수", "목", "금", "토"][max(0, min(6, weekday - 1))] }
    private var days: [Int] { classes.contains { $0.weekday == 1 || $0.weekday == 7 } ? [2, 3, 4, 5, 6, 7, 1] : [2, 3, 4, 5, 6] }
    private var firstHour: Int { min(8, classes.map { $0.startMinute / 60 }.min() ?? 8) }
    private var lastHour: Int { min(24, max(21, classes.map { ($0.endMinute + 59) / 60 }.max() ?? 21)) }
    var body: some View {
        if !typeSize.isAccessibilitySize {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Text("").frame(width: 30)
                    ForEach(days, id: \.self) { Text(Self.dayName($0)).font(.caption.weight(.semibold)).frame(maxWidth: .infinity) }
                }.frame(height: 34).background(Color(uiColor: .secondarySystemGroupedBackground))
                HStack(alignment: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        ForEach(firstHour..<lastHour, id: \.self) { Text("\($0)시").font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 30, height: 48, alignment: .top) }
                    }
                    GeometryReader { proxy in
                        let width = proxy.size.width / CGFloat(days.count)
                        ZStack(alignment: .topLeading) {
                            Path { p in
                                for i in 0...days.count { p.move(to: .init(x: CGFloat(i) * width, y: 0)); p.addLine(to: .init(x: CGFloat(i) * width, y: proxy.size.height)) }
                                for hour in firstHour...lastHour { let y = CGFloat(hour - firstHour) * 48; p.move(to: .init(x: 0, y: y)); p.addLine(to: .init(x: proxy.size.width, y: y)) }
                            }.stroke(BuildingDesign.line, lineWidth: 0.6)
                            ForEach(classes.filter(\.isValid)) { item in
                                if let day = days.firstIndex(of: item.weekday) {
                                    Text(item.title + (item.room.isEmpty ? "" : "\n" + item.room))
                                        .font(.system(size: 10, weight: .medium)).padding(4).frame(width: max(1, width - 3), height: max(4, CGFloat(item.endMinute - item.startMinute) / 60 * 48 - 2), alignment: .topLeading)
                                        .background(Self.colors[max(0, item.colorIndex) % 5], in: RoundedRectangle(cornerRadius: 4)).clipped()
                                        .offset(x: CGFloat(day) * width + 1, y: CGFloat(item.startMinute - firstHour * 60) / 60 * 48 + 1)
                                }
                            }
                        }
                    }.frame(height: CGFloat(lastHour - firstHour) * 48)
                }
            }.background(.white).clipShape(RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(BuildingDesign.line))
                .accessibilityHidden(true)
            Text("주간 미리보기 · 아래 수업을 선택하면 수정할 수 있어요.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct CampusClassEditorView: View {
    private let original: CampusClass?
    @EnvironmentObject private var planner: CampusPlannerStore
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var weekday: Int
    @State private var start: Date
    @State private var end: Date
    @State private var buildingNumber: String
    @State private var room: String
    init(item: CampusClass? = nil) {
        original = item
        _title = State(initialValue: item?.title ?? "")
        _weekday = State(initialValue: item?.weekday ?? CampusPlanning.calendar.component(.weekday, from: Date()))
        let day = CampusPlanning.calendar.startOfDay(for: Date())
        _start = State(initialValue: day.addingTimeInterval(Double(item?.startMinute ?? 540) * 60))
        _end = State(initialValue: day.addingTimeInterval(Double(item?.endMinute ?? 600) * 60))
        _buildingNumber = State(initialValue: item?.buildingNumber ?? "")
        _room = State(initialValue: item?.room ?? "")
    }
    private var candidate: CampusClass {
        var value = original ?? CampusClass(title: title, weekday: weekday, startMinute: 0, endMinute: 0, buildingNumber: buildingNumber, room: room, colorIndex: planner.data.classes.count % 5)
        value.title = title; value.weekday = weekday
        value.startMinute = CampusPlanning.minute(of: start, calendar: CampusPlanning.calendar)
        let endMinute = CampusPlanning.minute(of: end, calendar: CampusPlanning.calendar)
        value.endMinute = endMinute == 0 && value.startMinute > 0 ? 1440 : endMinute
        value.buildingNumber = buildingNumber.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "동", with: "")
        value.room = room; return value
    }
    var body: some View {
        Form {
            Section("수업 정보") {
                TextField("수업명", text: $title).accessibilityIdentifier("class.title")
                Picker("요일", selection: $weekday) { ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { Text(CampusWeekGrid.dayName($0) + "요일").tag($0) } }
                DatePicker("시작", selection: $start, displayedComponents: .hourAndMinute)
                DatePicker("종료", selection: $end, displayedComponents: .hourAndMinute)
                TextField("건물 번호 (선택)", text: $buildingNumber).keyboardType(.numbersAndPunctuation).accessibilityIdentifier("class.building")
                TextField("호실 (선택)", text: $room).accessibilityIdentifier("class.room")
            }
            if !title.isEmpty && !candidate.isValid { Text("수업명과 시작·종료 시간을 확인해 주세요. 자정을 넘는 수업은 요일별로 나눠 등록하세요.").font(.caption).foregroundStyle(.red) }
            if CampusPlanning.conflicts(candidate, with: planner.data.classes) { Text("등록된 수업과 시간이 겹쳐요.").font(.caption).foregroundStyle(.red) }
            Section {
                Button("저장") { planner.upsert(candidate); dismiss() }
                    .disabled(!candidate.isValid || CampusPlanning.conflicts(candidate, with: planner.data.classes)).accessibilityIdentifier("class.save")
                if let original { Button("수업 삭제", role: .destructive) { planner.removeClass(original.id); dismiss() } }
            }
        }.navigationTitle(original == nil ? "수업 추가" : "수업 수정").navigationBarTitleDisplayMode(.inline)
    }
}
