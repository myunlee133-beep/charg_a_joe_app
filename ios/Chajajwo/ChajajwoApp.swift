// xcode: set sdk=iOS

import SwiftUI
import UserNotifications

@main
struct ChajajwoApp: App {
    @StateObject private var store = Store()
    @StateObject private var lostFound = LostFoundAPI()

    init() {
        KakaoMapView.initSDK()
        RetiredVisitReminders.retire()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(lostFound)
                .environment(\.locale, Locale(identifier: "ko_KR"))
                .tint(Color.cjTealText)
                .preferredColorScheme(.light) // 다크모드여도 라이트 화면 그대로
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var shuttle = CircularShuttleService()
    @StateObject private var cityBus = CityBusService()
    @StateObject private var landmarks = LandmarkCollection()
    #if DEBUG
    @State private var previewDirections = false
    #endif

    private var shouldTrackShuttle: Bool {
        scenePhase == .active && store.tab == .home &&
        (store.homeFilter == .all || store.homeFilter == .shuttle)
    }

    var body: some View {
        // Retain visited screens and their sessions without TabView's five-item
        // limit, which otherwise moves the sixth destination into a More screen.
        ZStack {
            RetainedTab(selected: store.tab == .home) {
                if store.showDining { DiningView() } else { HomeView() }
            }
            RetainedTab(selected: store.tab == .dining) { DiningView() }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 0) {
                tab(.home, "홈", "house.fill")
                tab(.dining, "식당", "fork.knife")
                treasureTab
            }
            .padding(.top, 6).padding(.bottom, 4)
            .background(alignment: .top) {
                Rectangle().fill(.regularMaterial).ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 0.5) }
            }
        }
        .environmentObject(shuttle)
        .environmentObject(cityBus)
        .environmentObject(landmarks)
        #if DEBUG
        .fullScreenCover(isPresented: $previewDirections) {
            if ProcessInfo.processInfo.arguments.contains("-preview-building-directions") {
                BuildingDirectionsView(origin: CampusBuildingCatalog.search("학생회관").first,
                                       destination: CampusBuildingCatalog.search("중앙도서관").first)
            } else if ProcessInfo.processInfo.arguments.contains("-preview-building-route"),
                      let start = CampusBuildingCatalog.search("학생회관").first,
                      let end = CampusBuildingCatalog.search("중앙도서관").first,
                      let url = DirectionsURL.route(from: start.directionsEndpoint, to: end.directionsEndpoint) {
                DirectionsView(destination: url, name: "학생회관 → 중앙도서관")
            } else if let url = CampusBuildingCatalog.search("학생회관").first?.directionsURL {
                DirectionsView(destination: url, name: "학생회관")
            }
        }
        #endif
        .onAppear {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-preview-quests") { store.tab = .quests }
            if ProcessInfo.processInfo.arguments.contains(where: {
                ["-preview-directions", "-preview-building-directions", "-preview-building-route"].contains($0)
            }) { previewDirections = true }
            #endif
        }
        .overlay(alignment: .bottom) {
            if let t = store.toastText {
                Text(t)
                    .font(.uiSubMedium).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(Theme.inverse.opacity(0.92), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.bottom, 100)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.25), value: store.toastText)
        .task(id: shouldTrackShuttle) {
            guard shouldTrackShuttle else { return }
            async let campus: Void = shuttle.run()
            async let city: Void = cityBus.run()
            _ = await (campus, city)
        }
        .task { await store.refreshDining() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.refreshDining() } }
        }
    }

    private func tab(_ value: Store.Tab, _ title: String, _ icon: String) -> some View {
        Button { store.tab = value } label: {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 22, weight: .medium))
                Text(title).font(store.tab == value ? .uiTabSelected : .uiTab).lineLimit(1)
            }
            .foregroundStyle(store.tab == value ? Theme.brand : Theme.fgInactive)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(store.tab == value ? .isSelected : [])
        .accessibilityIdentifier("main-tab-\(title)")
    }
}

extension ContentView {
    /// 도감은 화면 전환이 아니라 홈 위에 덮어 여는 버튼이라 선택 상태가 없다.
    var treasureTab: some View {
        Button {
            store.showDining = false
            store.tab = .home
            store.showDex = true
        } label: {
            VStack(spacing: 2) {
                Image(systemName: "shippingbox.fill").font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Theme.acorn)
                (Text("보물 ") + Text("\(landmarks.ids.count)").foregroundStyle(Theme.acorn) + Text("/\(Landmark.all.count)"))
                    .font(.uiTab).monospacedDigit().lineLimit(1)
                    .foregroundStyle(Theme.fgInactive)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("보물 도감, \(Landmark.all.count)개 중 \(landmarks.ids.count)개 발견")
        .accessibilityIdentifier("main-tab-보물")
    }
}

private struct RetainedTab<Content: View>: View {
    let selected: Bool
    @ViewBuilder var content: () -> Content
    @State private var visited = false

    var body: some View {
        ZStack {
            if selected || visited {
                content()
                    .opacity(selected ? 1 : 0)
                    .allowsHitTesting(selected)
                    .accessibilityHidden(!selected)
                    .disabled(!selected)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { if selected { visited = true } }
        .onChange(of: selected) { _, value in if value { visited = true } }
    }
}
