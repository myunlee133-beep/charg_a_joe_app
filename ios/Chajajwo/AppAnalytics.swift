import SwiftUI
import Security
import UIKit

extension Notification.Name { static let accountIdentityChanged = Notification.Name("chargajoe.accountIdentityChanged") }

private enum AnalyticsVault {
    private static var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "org.chargajoe.chajajwo.analytics", kSecAttrAccount as String: "queue-v1"] }
    static func load() -> Data? {
        var q = query; q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?; guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess else { return nil }; return result as? Data
    }
    static func save(_ data: Data?) {
        SecItemDelete(query as CFDictionary)
        guard let data else { return }
        var q = query; q[kSecValueData as String] = data; q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }
}

@MainActor
final class AppAnalytics: ObservableObject {
    static let shared = AppAnalytics()
    static let consentKey = "cj_analytics_consent_v1"
    static let explanation = "화면 조회, 앱이 전면에 있는 이용시간, 앱 버전과 임의 방문 ID를 90일 동안 분석해 서비스를 개선합니다. 로그인하면 회원 ID와 연결됩니다. 위치·검색어·화면 내용은 보내지 않습니다. 동의하지 않아도 모든 기능을 이용할 수 있고, 찾아줘 설정에서 언제든 바꿀 수 있습니다."
    #if DEBUG
    static let environment = "qa"
    private let preview = ProcessInfo.processInfo.arguments.contains { $0.hasPrefix("-preview-") || $0 == "-ui-testing" }
    #else
    static let environment = "production"
    private let preview = false
    #endif
    @Published private(set) var allowed = false
    @Published private(set) var chosen = false
    @Published private(set) var deliveredEvents = 0
    @Published private(set) var lastDeliveredAt: Date?
    @Published private(set) var deliveryStatus = "대기"
    var needsConsent: Bool { !preview && !chosen }
    private let state = AnalyticsState(version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0", environment: environment)
    private var heartbeat: Timer?
    private var sending = false
    private var generation = 0, failures = 0
    private var retryAfter: TimeInterval = 0
    private var root = "home", base = "home"
    private var overlays: [(id: UUID, root: String, screen: String)] = []
    private var observer: NSObjectProtocol?
    private var elapsed: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private var current: String { overlays.last(where: { $0.root == root })?.screen ?? base }
    private init() {
        guard !preview else { return }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-analytics-reset-consent") { UserDefaults.standard.removeObject(forKey: Self.consentKey); AnalyticsVault.save(nil) }
        #endif
        chosen = UserDefaults.standard.object(forKey: Self.consentKey) != nil
        allowed = UserDefaults.standard.bool(forKey: Self.consentKey)
        state.identity(CommunityAPI.shared.analyticsOwner, elapsed: elapsed, wall: Date())
        state.setConsent(allowed, elapsed: elapsed, wall: Date()); state.restore(AnalyticsVault.load(), wall: Date())
        observer = NotificationCenter.default.addObserver(forName: .accountIdentityChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.identityChanged() }
        }
    }
    func setConsent(_ allow: Bool) {
        guard !preview else { return }
        chosen = true; allowed = allow; generation += 1; failures = 0; retryAfter = 0
        UserDefaults.standard.set(allow, forKey: Self.consentKey)
        state.setConsent(allow, elapsed: elapsed, wall: Date()); persist(); flush()
    }
    private func identityChanged() {
        state.identity(CommunityAPI.shared.analyticsOwner, elapsed: elapsed, wall: Date()); persist(); flush()
    }
    func selectRoot(_ root: String, screen: String) {
        guard !preview else { return }
        self.root = root; base = screen; state.changeScreen(current, elapsed: elapsed, wall: Date()); persist(); flush()
    }
    func push(_ screen: String, id: UUID) {
        guard !preview, !overlays.contains(where: { $0.id == id }) else { return }
        overlays.append((id, root, screen)); state.changeScreen(current, elapsed: elapsed, wall: Date()); persist(); flush()
    }
    func update(_ screen: String, id: UUID) {
        guard let index = overlays.firstIndex(where: { $0.id == id }) else { return }
        overlays[index].screen = screen; state.changeScreen(current, elapsed: elapsed, wall: Date()); persist(); flush()
    }
    func pop(_ id: UUID) {
        guard !preview else { return }
        overlays.removeAll { $0.id == id }; state.changeScreen(current, elapsed: elapsed, wall: Date()); persist(); flush()
    }
    func scene(_ phase: ScenePhase) {
        guard !preview else { return }
        heartbeat?.invalidate(); heartbeat = nil
        if phase == .active {
            identityChanged(); state.resume(current, elapsed: elapsed, wall: Date())
            heartbeat = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                Task { @MainActor in guard let self else { return }; self.state.tick(elapsed: self.elapsed, wall: Date()); self.persist(); self.flush() }
            }
        } else { state.pause(elapsed: elapsed, wall: Date()) }
        persist(); flush()
    }
    private func persist() { AnalyticsVault.save(allowed ? state.persisted() : nil) }
    func flush() {
        guard allowed, !sending, elapsed >= retryAfter else { return }
        let events = state.batch(wall: Date()); guard !events.isEmpty else { deliveryStatus = state.foreground ? "이벤트 대기" : "앱 전면 전환 대기"; return }
        let owner = state.owner, ids = Set(events.map(\.id)), sentGeneration = generation
        sending = true; deliveryStatus = "전송 중"
        Task {
            var background: UIBackgroundTaskIdentifier = .invalid
            background = UIApplication.shared.beginBackgroundTask(withName: "Analytics delivery") { }
            defer { sending = false; if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }
            do {
                guard let credentials = try await CommunityAPI.shared.analyticsCredentials(expectedOwner: owner) else {
                    deliveryStatus = "인증 상태 변경"; state.acknowledge(ids); persist(); return
                }
                var request = URLRequest(url: credentials.0.url.appendingPathComponent("rest/v1/rpc/analytics_ingest"), timeoutInterval: 15)
                request.httpMethod = "POST"; request.setValue(credentials.0.publishableKey, forHTTPHeaderField: "apikey")
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                if let bearer = credentials.1 { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
                request.httpBody = try JSONSerialization.data(withJSONObject: ["p_events": events.map(\.payload)])
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
                let code = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["code"] as? String ?? ""
                deliveryStatus = "HTTP \(http.statusCode)" + (code.isEmpty ? "" : " · " + String(code.prefix(12)))
                guard generation == sentGeneration, state.owner == owner else { return }
                if (200..<300).contains(http.statusCode) || [400, 422].contains(http.statusCode) {
                    state.acknowledge(ids); failures = 0; retryAfter = 0
                    if (200..<300).contains(http.statusCode) { deliveredEvents += ids.count; lastDeliveredAt = Date() }
                    persist()
                    if !state.queue.isEmpty { Task { @MainActor in self.flush() } }
                } else { throw URLError(.badServerResponse) }
            } catch {
                guard generation == sentGeneration else { return }
                if let error = error as? URLError { deliveryStatus = "네트워크 \(error.code.rawValue)" }
                failures = min(6, failures + 1); retryAfter = elapsed + min(120, pow(2, Double(failures)) * 2)
            }
        }
    }
}

private struct AnalyticsScreen: ViewModifier {
    let screen: String
    @State private var id = UUID()
    func body(content: Content) -> some View {
        content.onAppear { AppAnalytics.shared.push(screen, id: id) }.onChange(of: screen) { _, value in AppAnalytics.shared.update(value, id: id) }.onDisappear { AppAnalytics.shared.pop(id) }
    }
}
extension View { func analyticsScreen(_ name: String) -> some View { modifier(AnalyticsScreen(screen: name)) } }

enum WithdrawalReason: String, CaseIterable, Identifiable {
    case not_provided, not_useful, inaccurate, difficult, privacy, alternative, other
    var id: String { rawValue }
    var title: String {
        switch self { case .not_provided: "선택 안 함"; case .not_useful: "필요한 기능이 없어요"; case .inaccurate: "정보가 정확하지 않아요"; case .difficult: "사용하기 어려워요"; case .privacy: "개인정보가 걱정돼요"; case .alternative: "다른 서비스를 이용해요"; case .other: "기타" }
    }
}

struct AnalyticsSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var analytics = AppAnalytics.shared
    @ObservedObject private var account = CommunityAPI.shared
    @State private var reason = WithdrawalReason.not_provided
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("앱 이용 분석 선택 동의", isOn: Binding(get: { analytics.allowed }, set: analytics.setConsent)).accessibilityIdentifier("analytics.consent")
                } footer: { Text(AppAnalytics.explanation + " 동의를 철회하면 전송 대기 기록과 이 기기의 임의 방문 ID를 삭제합니다.") }
                Section("개인정보 안내") {
                    Link("개인정보 처리방침", destination: URL(string: "https://chargajoe-operations.vercel.app/privacy")!)
                    Text("정확한 위치, 검색어, 화면 내용, 기기 지문을 분석 서버로 전송하지 않습니다.")
                }
                if !account.analyticsOwner.isEmpty {
                    Section("계정") {
                        Button("로그아웃") { Task { await account.signOut() } }
                        Picker("탈퇴 사유 (선택)", selection: $reason) { ForEach(WithdrawalReason.allCases) { Text($0.title).tag($0) } }
                        Button("계정 영구 삭제", role: .destructive) { confirmDelete = true }.disabled(deleting)
                        Text("탈퇴 사유는 계정 삭제가 성공했을 때만 익명 통계로 저장합니다.").font(.caption)
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
                #if DEBUG
                Section("연결 테스트") {
                    Text("개발 앱 기록은 대시보드의 ‘연결 테스트’에만 표시됩니다.")
                    Text("전송 확인 \(analytics.deliveredEvents)건").accessibilityIdentifier("analytics.delivered")
                    Text(analytics.deliveryStatus).accessibilityIdentifier("analytics.status")
                    if let at = analytics.lastDeliveredAt { Text(at, style: .time) }
                }
                #endif
            }
            .navigationTitle("찾아줘 설정")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("닫기") { dismiss() } } }
            .confirmationDialog("계정을 영구 삭제할까요?", isPresented: $confirmDelete) {
                Button("계정과 연결 기록 영구 삭제", role: .destructive) {
                    deleting = true
                    Task { do { try await account.deleteAccount(reason: reason.rawValue); error = nil } catch { self.error = error.localizedDescription }; deleting = false }
                }
            } message: { Text("계정과 연결된 게시글·댓글·이용 기록을 복구할 수 없습니다. 사유 선택 여부는 탈퇴에 영향을 주지 않습니다.") }
        }
        .analyticsScreen("settings")
    }
}
