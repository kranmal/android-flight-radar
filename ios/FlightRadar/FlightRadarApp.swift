import BackgroundTasks
import SwiftUI
import UserNotifications

@main struct FlightRadarApp: App {
    @UIApplicationDelegateAdaptor(Delegate.self) private var delegate
    @Environment(\.scenePhase) private var phase
    private let radar = Radar.shared

    var body: some Scene {
        WindowGroup {
            Root().environment(radar).preferredColorScheme(.dark).tint(.go).dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .onOpenURL { u in if u.host() == "plane", u.pathComponents.count > 1 { radar.openPlane(u.pathComponents[1]) } else { radar.tab = .radar } }
        }
        .onChange(of: phase, initial: true) { old, now in
            if now == .active { radar.wake() }
            if now == .background { radar.rest(); Watch.plan() }
        }
        .backgroundTask(.appRefresh(Watch.id)) {
            await Watch.plan()
            await radar.cycle()
        }
    }
}

/// Asks iOS for a look while the app is closed. iOS decides when, or whether, it runs.
@MainActor enum Watch {
    nonisolated static let id = "io.github.kranmal.flightradar.check"
    static func plan() {
        guard Radar.shared.s.background else { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id); return }
        let r = BGAppRefreshTaskRequest(identifier: id)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }
}

/// Upright everywhere except desk mode.
@MainActor enum Turn {
    static var mask = UIInterfaceOrientationMask.portrait
    static func allow(_ m: UIInterfaceOrientationMask) {
        mask = m
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        for w in scene.windows { w.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: m)) { _ in }
    }
}

final class Delegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }
    func application(_ a: UIApplication, supportedInterfaceOrientationsFor w: UIWindow?) -> UIInterfaceOrientationMask { Turn.mask }

    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        if let hex = r.notification.request.content.userInfo["hex"] as? String { await MainActor.run { Radar.shared.openPlane(hex) } }
    }
}

struct Root: View {
    @Environment(Radar.self) private var radar

    var body: some View {
        @Bindable var radar = radar
        ZStack(alignment: .bottom) {
            if radar.desk { Desk() } else {
                TabView(selection: $radar.tab) {
                    Tab("Radar", systemImage: "dot.radiowaves.left.and.right", value: Radar.Tab.radar) { stack(.radar) { RadarScreen() } }
                    Tab("Nearby", systemImage: "list.bullet", value: Radar.Tab.list) { stack(.list) { Nearby() } }
                    Tab("Logbook", systemImage: "book.closed", value: Radar.Tab.logbook) { stack(.logbook) { Book() } }
                    Tab("Alerts", systemImage: "bell", value: Radar.Tab.alerts) { stack(.alerts) { Alerts() } }
                }
                .onChange(of: radar.tab) { radar.stopRain() }
            }
            if !radar.toast.isEmpty {
                Text(radar.toast).font(.main).foregroundStyle(Color.ground).padding(.horizontal, 18).padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Color.ink)).padding(.horizontal, 20).padding(.bottom, 74)
                    .transition(.opacity).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .animation(.easeOut(duration: 0.2), value: radar.toast)
        .background(Color.ground.ignoresSafeArea())
    }

    private func stack<C: View>(_ tab: Radar.Tab, @ViewBuilder _ root: () -> C) -> some View {
        NavigationStack(path: Binding { radar.paths[tab] ?? [] } set: { radar.paths[tab] = $0 }) {
            root().toolbarVisibility(.hidden, for: .navigationBar)
                .navigationDestination(for: Radar.Page.self) { page in
                    Group {
                        switch page {
                        case .plane(let hex): Detail(hex: hex)
                        case .settings: SettingsScreen()
                        case .sky(let seek): Sky(seek: seek)
                        case .station: StationScreen()
                        }
                    }
                    .toolbarVisibility(.hidden, for: .tabBar)
                }
        }
    }
}
