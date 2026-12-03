import SwiftUI

struct BuildingExplorerSheet: View {
    let building: CampusBuilding
    var onRestaurant: (Place) -> Void
    var onDirections: () -> Void
    var onHeightChange: (CGFloat) -> Void = { _ in }
    var initialKind: CampusAmenityKind? = nil
    var initialAmenity: CampusAmenity? = nil
    @Environment(\.dismiss) private var dismiss
    @StateObject private var planner = CampusPlannerStore.shared
    @State private var detent: PresentationDetent = .fraction(0.68)
    @State private var showingAmenity = false

    var body: some View {
        NavigationStack {
            BuildingOverviewView(building: building, onRestaurant: onRestaurant, onDirections: onDirections, initialKind: initialKind)
                .navigationDestination(isPresented: $showingAmenity) {
                    if let initialAmenity { CampusAmenityDetailView(amenity: initialAmenity) }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { dismiss() } label: { Image(systemName: "xmark").font(.subheadline.weight(.semibold)).frame(width: 44, height: 44) }
                            .accessibilityLabel("건물 정보 닫기").accessibilityIdentifier("building-explorer.close")
                    }
                }
        }
        .environmentObject(planner).tint(BuildingDesign.green)
        .environment(\.calendar, CampusPlanning.calendar)
        .environment(\.timeZone, CampusPlanning.calendar.timeZone)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeightChange($0) }
        .presentationDetents([.fraction(0.68), .large], selection: $detent)
        .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.68)))
        .presentationDragIndicator(.visible).presentationCornerRadius(22)
        .onAppear {
            showingAmenity = initialAmenity != nil
            if initialAmenity != nil || initialKind != nil { detent = .large }
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-preview-place-building") { detent = .large }
            #endif
        }
    }
}

private enum BuildingHubTab: String, CaseIterable {
    case facilities, food, guide
    var title: String { switch self { case .facilities: "시설정보"; case .food: "식당·카페·편의시설"; case .guide: "이용 안내" } }
    var identifier: String { switch self { case .facilities: "building.floors"; case .food: "building.food"; case .guide: "building.guide" } }
}

struct BuildingOverviewView: View {
    let building: CampusBuilding
    var onRestaurant: (Place) -> Void
    var onDirections: () -> Void
    @EnvironmentObject private var planner: CampusPlannerStore
    @State private var tab = BuildingHubTab.facilities
    @State private var amenityKind: CampusAmenityKind?

    init(building: CampusBuilding, onRestaurant: @escaping (Place) -> Void, onDirections: @escaping () -> Void, initialKind: CampusAmenityKind? = nil) {
        self.building = building; self.onRestaurant = onRestaurant; self.onDirections = onDirections
        _amenityKind = State(initialValue: initialKind)
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                VStack(alignment: .leading, spacing: 15) {
                    header
                    BuildingHeroPhoto(building: building, height: tab == .facilities ? 120 : 168)
                    BuildingDirectionsBanner(building: building)
                }.padding(.horizontal, 20).padding(.bottom, 12).background(Theme.bgPrimary)
                Section {
                    VStack(spacing: 18) {
                        switch tab {
                        case .facilities: BuildingFacilityTab(building: building, kind: $amenityKind)
                        case .food: BuildingFoodCards(building: building, onRestaurant: onRestaurant)
                        case .guide: guide
                        }
                    }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(BuildingDesign.canvas)
                } header: { tabStrip }
            }
        }
        .background(Theme.bgPrimary)
        .navigationTitle("").navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("building.hub")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(building.name).font(.uiTitle).foregroundStyle(Theme.fgPrimary).accessibilityAddTraits(.isHeader)
                Text(building.buildingNumberLabel + " · " + (building.details?.category ?? "캠퍼스 공간"))
                    .font(.uiSub).foregroundStyle(Theme.fgSecondary)
                if let english = building.details?.englishName { Text(english).font(.uiCaption).foregroundStyle(Theme.fgSecondary) }
            }
            Spacer(minLength: 0)
            Button { planner.toggleFavorite(building) } label: {
                Image(systemName: planner.data.favoriteBuildings.contains(building.id) ? "star.fill" : "star")
                    .font(.system(size: 19)).frame(width: 44, height: 44)
                    .foregroundStyle(Theme.acorn)
                    .background(Theme.fill, in: Circle())
            }
            .accessibilityLabel(planner.data.favoriteBuildings.contains(building.id) ? "즐겨찾기 해제" : "즐겨찾기 추가")
            .accessibilityIdentifier("building.favorite")
        }
    }

    private var tabStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 2) {
                ForEach(BuildingHubTab.allCases, id: \.rawValue) { option in
                    Button { tab = option } label: {
                        VStack(spacing: 12) {
                            Text(option.title).font(tab == option ? .uiHeadline : .uiBody).fixedSize()
                            Capsule().fill(tab == option ? Theme.brand : .clear).frame(height: 3)
                        }
                        .frame(minWidth: 72).padding(.top, 14).padding(.horizontal, 4)
                        .foregroundStyle(tab == option ? Theme.brand : Theme.fgSecondary)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier(option.identifier)
                    .accessibilityAddTraits(tab == option ? .isSelected : [])
                }
            }.padding(.horizontal, 15)
        }
        .scrollIndicators(.hidden).background(Theme.bgPrimary)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 18) {
            NavigationLink { BuildingGuideView(building: building, onDirections: onDirections) } label: {
                BuildingSurface {
                    VStack(alignment: .leading, spacing: 15) {
                        Text("건물 이용 정보").font(.headline).foregroundStyle(.primary)
                        Label(building.details?.phone ?? "대표전화 미등록", systemImage: "phone").font(.subheadline).foregroundStyle(.secondary)
                        Label("운영기관 홈페이지·접근성·공식 안내", systemImage: "info.circle").font(.subheadline).foregroundStyle(.secondary)
                        Text("이용 안내 자세히 보기  ›").font(.subheadline.weight(.semibold))
                    }
                }
            }.buttonStyle(.plain)
            NavigationLink { BuildingIndoorView(building: building) } label: {
                BuildingSurface { Label("내부 공간 찾기 · 층과 호실 안내", systemImage: "mappin.and.ellipse").font(.headline).frame(minHeight: 44) }
            }.buttonStyle(.plain).accessibilityIdentifier("building.indoor")
            NavigationLink { BuildingFacilityStatusView(building: building) } label: {
                BuildingSurface { Label("시설 현황 · 운영시간 확인", systemImage: "chart.bar.xaxis").font(.headline).frame(minHeight: 44) }
            }.buttonStyle(.plain).accessibilityIdentifier("building.status")
            NavigationLink { CampusTimetableView() } label: {
                BuildingSurface { Label(planner.data.classes.isEmpty ? "내 시간표 등록" : "내 시간표 · 수업 \(planner.data.classes.count)개", systemImage: "calendar").font(.headline).frame(minHeight: 44) }
            }.buttonStyle(.plain).accessibilityIdentifier("building.timetable")
            NavigationLink { CampusScheduleRouteView(building: building) } label: {
                BuildingSurface { Label("내 일정과 건물 간 동선 확인", systemImage: "point.topleft.down.to.point.bottomright.curvepath").font(.headline).frame(minHeight: 44) }
            }.buttonStyle(.plain)
            if let photo = CampusBuildingPhoto.photo(for: building) {
                VStack(alignment: .leading, spacing: 3) {
                    PlaceSourceLink(title: photo.credit, value: photo.photoURL)
                    Text("사진 자료 확인 · \(photo.checkedAt)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct BuildingFacilityTab: View {
    let building: CampusBuilding
    @Binding var kind: CampusAmenityKind?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            NavigationLink { BuildingFloorView(building: building) } label: {
                Label("연구실·지도교수·시설 검색", systemImage: "magnifyingglass").font(.uiSub)
                    .foregroundStyle(Theme.fgSecondary).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).padding(.horizontal, 14)
                    .background(Theme.bgPrimary, in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
            }.accessibilityIdentifier("building.facility-search")
            BuildingAmenityDirectory(building: building, kind: $kind)
        }
    }
}
