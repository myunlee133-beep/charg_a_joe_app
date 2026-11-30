import SwiftUI
import CoreLocation

struct HomeView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var lf: LostFoundAPI
    @EnvironmentObject var shuttle: CircularShuttleService
    @State private var selectedLostPinID: String?
    @State private var selectedMapQuest: Quest?
    @State private var selectedQuestGroup: QuestMapGroup?
    @State private var zoomRequest = 0
    @State private var query = ""
    @State private var focusedBuilding: CampusBuilding?
    @State private var exploredBuilding: CampusBuilding?
    @State private var focusedAmenity: CampusAmenity?
    @State private var browsingAmenities = false
    @State private var amenityKind: CampusAmenityKind?
    @State private var buildingAmenityKind: CampusAmenityKind?
    @State private var explorerHeight: CGFloat = 0
    @State private var openVisitTasks = false
    @State private var pendingBuildingRoute: CampusBuilding?
    @State private var buildingDirectionsRequest: BuildingDirectionsRequest?
    @State private var focusSerial = 0
    @StateObject private var userLocation = UserLocationService()
    @Environment(\.scenePhase) private var scenePhase
    @State private var userFocusSerial = 0
    @State private var pendingUserFocus = false
    @State private var showLocationSettings = false
    @State private var placeSheet = SheetDetent.normal  // 건물·분실물 핀·정류장·식단 시트 단계
    @State private var bottomHeight: CGFloat = 0        // 하단 시트 높이. 내 위치 버튼을 그 위에 둔다
    @State private var showAnalyticsSettings = false
    @State private var topBarBottom: CGFloat = 0
    @State private var mapFrame: CGRect = .zero
    @FocusState private var searchFocused: Bool
    @StateObject private var landmarks = LandmarkCollection()
    @State private var arLandmark: Landmark?
    @State private var showDex = false

    private var searchResults: [CampusBuilding] { CampusBuildingCatalog.search(query, includeFacilityNames: false) }
    private var amenityResults: [CampusAmenity] {
        let key = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.allSatisfy({ $0.isNumber || $0 == "-" || $0 == "동" }) ? [] : CampusAmenities.search(query)
    }
    private var browsedAmenities: [CampusAmenity] {
        CampusAmenities.mapGroups(kind: amenityKind).flatMap(\.amenities)
    }
    private var hasSearchText: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    // The three pre-existing example hubs are NOT official centers: do not render them.
    private var places: [Place] {
        if store.lostMapOnly || browsingAmenities { return [] }
        return Place.all.filter {
            switch store.homeFilter {
            case .all: $0.type != .hub
            case .quests, .hubs: false
            case .food: $0.type == .food
            case .shuttle: $0.type == .stop
            }
        }
    }
    private var lostPins: [LostFoundMapPin] {
        [] // 식당·셔틀 전용 빌드
    }
    private var quests: [Quest] {
        [] // 식당·셔틀 전용 빌드
    }
    private var hereCoordinate: CampusCoordinate? {
        userLocation.coordinate.map { CampusCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
    }
    private var nearbyTreasures: [Landmark] {
        hereCoordinate.map { Landmark.nearby(to: $0, excluding: landmarks.ids) } ?? []
    }
    private var counts: [String: Int] {
        Dictionary(grouping: store.items, by: \.hub).mapValues(\.count)
    }

    var body: some View {
        ZStack(alignment: .top) {
            mainMap

            topBar
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { topBarBottom = $0 }
        }
        .overlay(alignment: .bottomTrailing) {
            myLocationButton
                .padding(.trailing, 16)
                .padding(.bottom, bottomHeight + 16) // 지금 떠 있는 하단 시트 바로 위
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) { // 시트가 없을 때도 높이 0으로 재도록 감싼다
                bottomContent
            }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomHeight = $0 }
        }
        .onChange(of: placeSheetKey) { _, _ in placeSheet = .normal }
        .fullScreenCover(item: $arLandmark) { landmark in
            LandmarkARView(landmark: landmark, collection: landmarks)
        }
        .fullScreenCover(isPresented: $showDex) { LandmarkDexView(collection: landmarks, here: hereCoordinate).analyticsScreen("treasure") }
        .sheet(isPresented: $showAnalyticsSettings) { AnalyticsSettingsView() }
        .sheet(item: $store.selectedQuest) { QuestDetailView(quest: $0) }
        .sheet(item: $buildingDirectionsRequest) { request in
            BuildingDirectionsView(destination: request.destination)
        }
        .sheet(item: $exploredBuilding, onDismiss: {
            explorerHeight = 0
            openVisitTasks = false
            focusedAmenity = nil
            if let building = pendingBuildingRoute {
                pendingBuildingRoute = nil
                buildingDirectionsRequest = .init(destination: building)
            }
        }) { building in
            BuildingExplorerSheet(building: building, onRestaurant: { place in
                exploredBuilding = nil
                browsingAmenities = false
                clearMapSelection()
                store.select(place.id)
            }, onDirections: {
                pendingBuildingRoute = building
                exploredBuilding = nil
            }, onHeightChange: { explorerHeight = $0 }, showTasksOnOpen: openVisitTasks,
               initialKind: buildingAmenityKind, initialAmenity: focusedAmenity)
        }
        .sheet(item: $selectedQuestGroup) { group in
            NavigationStack {
                List(group.quests) { quest in
                    NavigationLink { QuestDetailView(quest: quest) } label: { QuestRow(quest: quest) }
                }
                .navigationTitle("이 장소의 퀘스트 \(group.quests.count)개")
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("닫기") { selectedQuestGroup = nil } } }
            }
        }
        .onChange(of: store.homeFilter) { _, _ in selectedMapQuest = nil }
        .onChange(of: quests.map(\.id)) { _, ids in
            if let selectedMapQuest, !ids.contains(selectedMapQuest.id) { self.selectedMapQuest = nil }
        }
        .onChange(of: store.sel) { _, _ in
            if store.open { focusedBuilding = nil }
        }
        .ignoresSafeArea(.keyboard) // 키보드가 올라와도 하단 시트가 같이 밀려 올라오지 않게
        .onAppear {
            if scenePhase == .active && store.tab == .home { userLocation.start() }
            Task { await lf.prepare() }
            if let id = store.lostPinID { selectedLostPinID = id }
            openPendingVisit()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-preview-map-selected") { selectedMapQuest = store.quests.first }
            if ProcessInfo.processInfo.arguments.contains("-preview-map-building-center") { store.homeFilter = .food }
            if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-preview-place-building"),
               ProcessInfo.processInfo.arguments.indices.contains(index + 1),
               let building = CampusBuildingCatalog.all.first(where: { $0.number == ProcessInfo.processInfo.arguments[index + 1] }) {
                focus(on: building, preserveFilter: true)
                exploredBuilding = building
            }
            if ProcessInfo.processInfo.arguments.contains("-preview-treasure-dex") { showDex = true }
            if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-preview-treasure-ar"),
               i + 1 < ProcessInfo.processInfo.arguments.count {
                arLandmark = Landmark.all.first { $0.id == ProcessInfo.processInfo.arguments[i + 1] }
            }
            #endif
        }
        .onChange(of: store.lostPinID) { _, newValue in selectedLostPinID = newValue }
        .onReceive(NotificationCenter.default.publisher(for: CampusVisitNotifications.selected)) { _ in openPendingVisit() }
        .onDisappear { userLocation.stop(); pendingUserFocus = false }
        .onChange(of: store.tab) { _, tab in
            if tab == .home && scenePhase == .active { userLocation.start() }
            else { userLocation.stop(); pendingUserFocus = false; searchFocused = false }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && store.tab == .home { userLocation.start() }
            else { userLocation.stop(); pendingUserFocus = false }
        }
        .onChange(of: userLocation.coordinate?.latitude) { _, _ in
            if pendingUserFocus, userLocation.coordinate != nil {
                pendingUserFocus = false
                focusedBuilding = nil
                store.closeSheet()
                userFocusSerial += 1
            }
        }
        .alert("위치 접근 권한이 필요해요", isPresented: $showLocationSettings) {
            Button("설정 열기") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("취소", role: .cancel) { }
        } message: {
            Text("현재 위치를 지도에 표시하려면 iPhone 설정에서 찾아줘의 위치 접근을 허용해주세요.")
        }
    }


    private var mainMap: some View {
        KakaoMapView(places: places, counts: counts, selected: store.open ? store.sel : "", bottomInset: max(bottomHeight, exploredBuilding == nil ? 0 : explorerHeight + 32),
                     topObstruction: focusedBuilding == nil ? 0 : topBarBottom,
                     focusedBuilding: focusedBuilding, focusSerial: focusSerial,
                     userCoordinate: userLocation.coordinate,
                     userHeadingDegrees: userLocation.headingDegrees,
                     userFocusSerial: userFocusSerial,
                     lostPins: lostPins, lostFocusID: store.lostPinID,
                     lostFocusSerial: store.lostFocusSerial,
                     quests: quests, shuttle: shuttle,
                     treasures: nearbyTreasures,
                     onTreasureSelect: { id in arLandmark = Landmark.all.first { $0.id == id } },
                     selectedQuestID: selectedMapQuest?.id, zoomRequest: zoomRequest,
                     amenityGroups: browsingAmenities ? CampusAmenities.mapGroups(kind: amenityKind) : [],
                     onSelectAmenityBuilding: { building in focus(on: building, preserveFilter: true) },
                     onQuestSelect: { id in
                         searchFocused = false
                         focusedBuilding = nil; selectedLostPinID = nil; store.closeSheet()
                         selectedMapQuest = store.quests.first { $0.id == id }
                     }, onQuestGroupSelect: { ids in
                         selectedQuestGroup = .init(id: ids.joined(separator: "-"), quests: store.quests.filter { ids.contains($0.id) })
                     }, onDeselect: {
                         clearMapSelection()
                     }, onSelectBuilding: { building in
                         focus(on: building, preserveFilter: true)
                     }, onSelect: { id in
                         searchFocused = false
                         selectedMapQuest = nil
                         focusedBuilding = nil
                         selectedLostPinID = nil
                         store.select(id)
                     }, onSelectLost: { id in
                         searchFocused = false
                         selectedMapQuest = nil
                         focusedBuilding = nil
                         store.closeSheet()
                         selectedLostPinID = id
                     })
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { mapFrame = $0 }
            .ignoresSafeArea(edges: .top)
    }

    // 칩(퀘스트·분실물·식당·셔틀)으로 거른 지도에는 하단 시트를 띄우지 않는다. 핀을 누르면 그 핀의 시트가 뜬다.
    @ViewBuilder private var bottomContent: some View {
        if let quest = selectedMapQuest {
            MapQuestPreview(quest: quest, onClose: { selectedMapQuest = nil }).padding(12)
        } else if let building = focusedBuilding {
            buildingCard(building)
        } else if browsingAmenities {
            amenityBrowser
        } else if let id = selectedLostPinID, let pin = lf.pins.first(where: { $0.id == id }) {
            lostPinCard(pin)
        } else if store.open, let place = Place.byID[store.sel], place.type == .stop {
            HomePlaceCard(place: place, detent: $placeSheet)
        } else if store.open { // 식당은 날짜별 아침·점심·저녁 식단 시트, 거점은 보관 물품 시트
            SheetView(detent: $placeSheet)
        }
    }

    /// 지금 떠 있는 장소 시트. 다른 장소를 고르면 시트를 기본 높이로 다시 연다.
    private var placeSheetKey: String {
        "\(focusedBuilding?.id ?? "")|\(selectedLostPinID ?? "")|\(store.open ? store.sel : "")"
    }

    /// Standard map-app locate button. GPS is displayed continuously, but camera only
    /// recenters on explicit request: panning/searching a building remains user-controlled.
    private var myLocationButton: some View {
        let clearHeight = mapFrame.height - max(0, topBarBottom - mapFrame.minY) - bottomHeight
        let compact = mapFrame.height > 0 && clearHeight < 210
        let controlsLayout = compact ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .trailing, spacing: 10))
        let zoomLayout = compact ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        return VStack(alignment: .trailing, spacing: 5) {
            if userLocation.approximateLocation && userLocation.coordinate != nil {
                Text("대략적인 위치")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(hex: 0x182A30))
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(.white, in: Capsule())
            }
            controlsLayout {
                zoomLayout {
                    Button { zoomRequest += 1 } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                        .accessibilityLabel("지도 확대")
                    if compact { Divider().frame(height: 28) }
                    else { Divider().frame(width: 28) }
                    Button { zoomRequest -= 1 } label: { Image(systemName: "minus").frame(width: 44, height: 44) }
                        .accessibilityLabel("지도 축소")
                }
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.cjTealText)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                Button(action: focusMyLocation) {
                    Image(systemName: userLocation.coordinate == nil ? "location" : "location.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x287AF0))
                        .frame(width: 52, height: 52)
                        .background(.white, in: Circle())
                        .overlay(Circle().stroke(Color(hex: 0xDDE7E8), lineWidth: 1))
                        .shadow(color: .black.opacity(0.20), radius: 7, y: 2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("내 위치로 이동")
                .accessibilityHint("현재 위치가 확인되면 지도의 중심이 내 위치로 이동합니다")
            }
        }
    }

    private func focusMyLocation() {
        searchFocused = false
        if userLocation.authorizationStatus == .denied || userLocation.authorizationStatus == .restricted {
            showLocationSettings = true
            return
        }
        userLocation.start()
        if let _ = userLocation.coordinate {
            pendingUserFocus = false
            focusedBuilding = nil
            store.closeSheet()
            userFocusSerial += 1
        } else {
            pendingUserFocus = true
            store.toast(userLocation.errorMessage ?? "현재 위치를 확인하고 있어요")
        }
    }

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 34, height: 34).background(Color.cjTeal, in: RoundedRectangle(cornerRadius: 10))
                    Text("찾아줘").font(.title3.weight(.heavy))
                }
                .padding(.vertical, 4).padding(.leading, 4).padding(.trailing, 12)
                .background(Color.cjSurface.opacity(0.95), in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle()).onTapGesture { showAnalyticsSettings = true }
                .accessibilityAction { showAnalyticsSettings = true }
                .accessibilityElement(children: .ignore).accessibilityLabel("찾아줘 설정").accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("analytics.settings")
                Spacer()
                Button { showDex = true } label: {
                    Label("\(landmarks.ids.count)/\(Landmark.all.count)", systemImage: "shippingbox.fill")
                        .font(.subheadline.weight(.bold)).foregroundStyle(Color.cjTealText)
                        .padding(.horizontal, 12).frame(height: 42)
                        .background(Color.cjSurface.opacity(0.95), in: RoundedRectangle(cornerRadius: 14))
                }
                .accessibilityLabel("보물 도감, \(Landmark.all.count)개 중 \(landmarks.ids.count)개 발견")
                Button {
                    searchFocused = false
                    buildingDirectionsRequest = .init()
                } label: {
                    Label("길찾기", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Color.cjSurface, in: RoundedRectangle(cornerRadius: 14))
                }
                .accessibilityLabel("건물 간 길찾기")
                .accessibilityIdentifier("directions.plan")
            }

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.primary)
                TextField("건물·카페·편의점·약국 검색", text: $query)
                    .submitLabel(.search)
                    .focused($searchFocused)
                    .onSubmit(search)
                    .onChange(of: query) { _, newValue in
                        if !newValue.isEmpty { focusedBuilding = nil }
                        AppAnalytics.shared.selectRoot("home", screen: newValue.isEmpty ? (store.homeFilter == .shuttle ? "shuttle" : "home") : "search")
                    }
                if hasSearchText {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Color.cjSub)
                    }
                    .accessibilityLabel("검색어 지우기")
                }
            }
            .padding(.horizontal, 16).frame(height: 48)
            .background(Color.cjSurface, in: RoundedRectangle(cornerRadius: 14)).shadow(radius: 4, y: 2)

            if hasSearchText {
                searchResultsPanel
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("전체", symbol: "square.grid.2x2.fill", filter: .all)
                    chip("식당", symbol: "fork.knife", filter: .food)
                    Button {
                        browsingAmenities.toggle(); amenityKind = nil
                        focusedBuilding = nil; focusedAmenity = nil; query = ""; searchFocused = false
                        store.closeSheet(); store.lostMapOnly = false; store.homeFilter = .all
                    } label: {
                        Label("편의시설", systemImage: "basket.fill").font(.subheadline.weight(.medium))
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .foregroundStyle(browsingAmenities ? Color.white : .primary)
                            .background(browsingAmenities ? Color.cjTeal : Color.cjSurface, in: Capsule()).shadow(radius: 3, y: 2)
                    }.accessibilityIdentifier("map.amenities")
                    chip("셔틀", symbol: "bus.fill", filter: .shuttle)
                }
                .padding(.vertical, 4)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8)
    }

    private func chip(_ title: String, symbol: String, filter: Store.HomeFilter) -> some View {
        let on = !browsingAmenities && !store.lostMapOnly && store.homeFilter == filter
        return Button {
            browsingAmenities = false; amenityKind = nil; focusedAmenity = nil
            store.lostMapOnly = false
            selectedLostPinID = nil
            store.homeFilter = filter
            store.closeSheet()
            focusedBuilding = nil
        } label: {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(on ? Color.white : Color.primary)
                .padding(.horizontal, 16).frame(minHeight: 44)
                .background(on ? Color.cjTeal : Color.cjSurface, in: Capsule()).shadow(radius: 4, y: 2)
        }
    }

    // The Kakao map is hosted inside a UIKit view. A system-adaptive `.primary`
    // foreground can be resolved against a different appearance than this overlay's
    // background. Use an explicit high-contrast palette for the entire results panel.
    // The panel intentionally stays white in both light and dark appearance.
    private enum SearchResultColors {
        static let background = Color(hex: 0xFFFFFF)
        static let title = Color(hex: 0x182A30)
        static let secondary = Color(hex: 0x4A6067)
        static let accent = Color(hex: 0x0D7569)
        static let separator = Color(hex: 0xDDE7E8)
    }

    private var searchResultsPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("검색 결과 \(searchResults.count + amenityResults.count)개")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(SearchResultColors.secondary)
                Spacer()
                Text("시설·건물 상세 보기")
                    .font(.caption2)
                    .foregroundStyle(SearchResultColors.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)

            Rectangle().fill(SearchResultColors.separator).frame(height: 1)
            if searchResults.isEmpty && amenityResults.isEmpty {
                Text(CampusBuildingCatalog.all.isEmpty ? "건물 데이터를 불러오지 못했어요" : "일치하는 건물이나 장소가 없어요")
                    .font(.subheadline)
                    .foregroundStyle(SearchResultColors.secondary)
                    .padding(16)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if !amenityResults.isEmpty {
                            searchSectionTitle("시설", count: amenityResults.count)
                            ForEach(amenityResults) { amenity in
                                Button { openAmenity(amenity) } label: { CampusAmenityRow(amenity: amenity, showBuilding: true) }
                                    .buttonStyle(.plain).accessibilityIdentifier("amenity-result-\(amenity.id)")
                                Divider().padding(.leading, 66)
                            }
                        }
                        if !searchResults.isEmpty { searchSectionTitle("건물", count: searchResults.count) }
                        ForEach(searchResults) { building in
                            Button { focus(on: building) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "building.2.fill")
                                        .foregroundStyle(SearchResultColors.accent)
                                        .frame(width: 25)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(building.name)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(SearchResultColors.title)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                        Text(building.buildingNumberLabel)
                                            .font(.caption)
                                            .foregroundStyle(SearchResultColors.secondary)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    Image(systemName: "location.fill")
                                        .foregroundStyle(SearchResultColors.accent)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .accessibilityIdentifier("building-result-\(building.id)")
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(building.displayTitle), 건물 정보 보기")
                            Rectangle().fill(SearchResultColors.separator)
                                .frame(height: 1)
                                .padding(.leading, 48)
                        }
                    }
                }
                .frame(height: min(320, CGFloat(amenityResults.count) * 100 + CGFloat(searchResults.count) * 66 + CGFloat((amenityResults.isEmpty ? 0 : 1) + (searchResults.isEmpty ? 0 : 1)) * 38))
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .background(SearchResultColors.background, in: RoundedRectangle(cornerRadius: 14))
        .environment(\.colorScheme, .light)
        .shadow(radius: 5, y: 3)
    }

    private func searchSectionTitle(_ name: String, count: Int) -> some View {
        HStack { Text(name).font(.caption.weight(.bold)); Text("\(count)").font(.caption); Spacer() }
            .foregroundStyle(SearchResultColors.secondary).padding(.horizontal, 14).padding(.vertical, 9)
            .background(Color(hex: 0xf5f8f6))
    }

    private func openAmenity(_ amenity: CampusAmenity) {
        focus(on: amenity.building, preserveFilter: true)
        focusedAmenity = amenity
        buildingAmenityKind = amenity.kind
        exploredBuilding = amenity.building
    }

    private var amenityBrowser: some View {
        SwipeSheet(detent: $placeSheet) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("캠퍼스 편의시설").font(.headline)
                    Text("건물과 층까지 한눈에").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { browsingAmenities = false } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                    .accessibilityLabel("편의시설 목록 닫기")
            }
        } content: {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    amenityFilter(nil)
                    ForEach(CampusAmenityKind.everyday, id: \.self) { amenityFilter($0) }
                }
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(browsedAmenities) { amenity in
                        Button { openAmenity(amenity) } label: { CampusAmenityRow(amenity: amenity, showBuilding: true) }
                            .buttonStyle(.plain).accessibilityIdentifier("amenity-browse-\(amenity.id)")
                        Divider().padding(.leading, 66)
                    }
                }
            }.frame(height: placeSheet == .expanded ? 380 : 190)
            Text("\(browsedAmenities.count)곳 · 지도 표시는 시설이 있는 건물 위치예요").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func amenityFilter(_ item: CampusAmenityKind?) -> some View {
        Button { amenityKind = item } label: {
            Text(item?.title ?? "전체").font(.subheadline.weight(.semibold)).padding(.horizontal, 15).frame(minHeight: 44)
                .foregroundStyle(amenityKind == item ? Color.white : .primary)
                .background(amenityKind == item ? BuildingDesign.green : Color.cjInset, in: Capsule())
        }.buttonStyle(.plain).accessibilityIdentifier("map-amenity-filter.\(item?.rawValue ?? "all")")
    }

    private func clearMapSelection() {
        selectedMapQuest = nil
        focusedBuilding = nil
        focusedAmenity = nil
        selectedLostPinID = nil
        store.closeSheet()
    }

    private func focus(on building: CampusBuilding, preserveFilter: Bool = false) {
        openVisitTasks = false
        searchFocused = false
        clearMapSelection()
        selectedQuestGroup = nil
        pendingUserFocus = false
        if !preserveFilter {
            store.filter = nil
            store.homeFilter = .all
            store.lostMapOnly = false
        }
        placeSheet = .normal
        focusedBuilding = building
        focusedAmenity = nil
        buildingAmenityKind = browsingAmenities ? amenityKind : nil
        focusSerial += 1  // Repeat taps on the same building still recenter the camera.
        query = ""        // Close results so the map location is clearly visible.
    }

    private func openPendingVisit() {
        guard let id = UserDefaults.standard.string(forKey: CampusVisitNotifications.pendingKey),
              let building = CampusBuildingCatalog.all.first(where: { $0.id == id }) else { return }
        UserDefaults.standard.removeObject(forKey: CampusVisitNotifications.pendingKey)
        store.tab = .home; store.showDining = false
        focus(on: building, preserveFilter: true)
        exploredBuilding = building
        openVisitTasks = true
    }

    private func buildingCard(_ building: CampusBuilding) -> some View {
        SwipeSheet(detent: $placeSheet) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(building.buildingNumberLabel).font(.caption.weight(.bold)).foregroundStyle(BuildingDesign.green)
                    Text(building.name).font(.headline).accessibilityAddTraits(.isHeader)
                    if let english = building.details?.englishName { Text(english).font(.caption).foregroundStyle(Color.cjSub) }
                }
                Spacer()
                Button { focusedBuilding = nil } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(Color.cjSub)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel("건물 상세정보 닫기")
                .accessibilityIdentifier("close-building-details")
            }
        } content: {
            BuildingAmenityBadges(building: building) { kind in buildingAmenityKind = kind; exploredBuilding = building }
            HStack(spacing: 10) {
                Button { exploredBuilding = building } label: {
                    Label("건물 상세", systemImage: "square.3.layers.3d")
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color.cjTeal, in: RoundedRectangle(cornerRadius: 12))
                        .foregroundStyle(.white)
                }
                .accessibilityIdentifier("expand-building-details")
                if let url = building.directionsURL {
                    DirectionsButton(destination: url, name: building.name) {
                        Label("길찾기", systemImage: "arrow.triangle.turn.up.right.diamond")
                            .frame(minWidth: 90, minHeight: 48)
                            .background(Color.cjInset, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
        }
    }

    private func lostPinCard(_ pin: LostFoundMapPin) -> some View {
        SwipeSheet(detent: $placeSheet) {
            HStack {
                Image(systemName: pin.kind == .center ? "cross.case.fill" : "shippingbox.fill")
                    .foregroundStyle(Color.cjTeal)
                Text(pin.title).font(.headline)
                Spacer()
                Button { selectedLostPinID = nil } label: { Image(systemName: "xmark.circle.fill") }
            }
        } content: {
            if let center = lf.center(pin.id) {
                Text("\(center.building) · \(center.room)").font(.subheadline)
                Text(center.weekdayHours ?? "운영시간 확인 필요").font(.caption).foregroundStyle(Color.cjTealText)
                Text(center.weekendHolidayNote).font(.caption).foregroundStyle(.secondary)
                if let phone = center.phone, let url = URL(string: "tel:\(phone)") { Link("전화 문의", destination: url) }
            } else {
                Text(pin.kind == .found ? "회원이 등록한 습득 위치입니다." : "회원의 분실 추정 위치입니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("분실물 상세·신고 보기") { store.tab = .lostFound }
                .font(.subheadline.weight(.bold))
        }
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        searchFocused = false
        guard !q.isEmpty else { return }
        let buildings = searchResults
        if amenityResults.count == 1, buildings.isEmpty, let amenity = amenityResults.first {
            openAmenity(amenity)
        } else if !amenityResults.isEmpty {
            return
        } else if buildings.count == 1, let onlyBuilding = buildings.first {
            focus(on: onlyBuilding)
        } else if !buildings.isEmpty {
            // Never arbitrarily discard other matches or jump to only the first one.
            return
        } else if let pin = lf.pins.first(where: { $0.title.localizedCaseInsensitiveContains(q) }) {
            // Search only verified center locations and server-backed user reports.
            // The old locally seeded demo items and hubs must not reappear here.
            focusedBuilding = nil
            query = ""
            store.filter = nil
            store.homeFilter = .all
            store.closeSheet()
            store.lostMapOnly = true
            store.lostPinID = pin.id
            store.lostFocusSerial += 1
            selectedLostPinID = pin.id
        } else if let p = Place.all.first(where: {
            $0.type != .hub && $0.name.localizedCaseInsensitiveContains(q)
        }) {
            focusedBuilding = nil
            query = ""
            store.filter = nil
            store.homeFilter = .all
            store.lostMapOnly = false
            store.select(p.id)
        } else if let quest = store.quests.first(where: { ($0.title + $0.place).localizedCaseInsensitiveContains(q) }) {
            store.selectedQuest = quest
        } else {
            store.toast("'\(q)' 검색 결과가 없어요")
        }
    }
}
