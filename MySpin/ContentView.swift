// ContentView.swift
// Główny ekran — BT handshake → WiFi → TCP → dane z motocykla

import SwiftUI
import UniformTypeIdentifiers
import Combine
import UIKit

struct ContentView: View {

    @StateObject var bt         = BTManager()
    @StateObject var session    = MySpinSession()
    @StateObject var renderer   = FrameRenderer(width: 864, height: 320)
    @StateObject var motion      = MotionManager()
    @StateObject var nowPlaying  = NowPlayingManager()
    @StateObject var spotify     = SpotifyWebManager()
    @StateObject var recorder    = SessionRecorder()
    @StateObject var replay      = ReplayManager()
    @StateObject var weather     = WeatherManager()
    @StateObject var snakeGame   = SnakeGame()
    @StateObject var mapSnap     = MapSnapshotManager()
    @StateObject var perfMeter   = PerfMeter()
    @StateObject var navManager  = NavManager()
    @StateObject var lyrics      = LyricsManager()
    @StateObject var memories    = MemoriesManager()
    @StateObject var segments    = SegmentManager()
    @StateObject var bikeLink    = BikeLinkManager()
    @StateObject var tyres       = TyreSensors()
    @StateObject var fallAlarm   = FallAlarm()
    @State var alerts            = DashAlerts()
    @State var showLayoutEditor  = false
    @State var showSegments      = false
    @State var showBusViewer     = false
    @State var showSettings      = false
    /// Kalibracja dwupunktowa w ustawieniach — zwinięta, bo ustawia się ją raz.
    @State var showTwoPointCal   = false
    /// Do którego miejsca przewinąć ustawienia po otwarciu (np. po tapnięciu pigułki CAN).
    @State var settingsAnchor: String? = nil
    @State var navSearchText     = ""
    @State var routePlanner: RoutePlanner? = nil
    @State var showGPXImport = false
    @StateObject var videoProvider = VideoFrameProvider()
    @ObservedObject var storage  = SessionStorage.shared
    @ObservedObject var rideDigests = RideDigestStore.shared
    @ObservedObject var widgetFeed = WidgetFeed.shared
    @Environment(\.colorScheme) var scheme
    /// Sensors opened by hand on the main screen while not riding.
    @State var showLive = false

    // Podsumowanie sesji — gdy non-nil wyświetlamy RideSheet (ten sam widok co trasa z biblioteki)
    @State var sessionSummary:      SessionSummary? = nil
    @State var showLibrary:         Bool = false
    @State var showPlayer:          Bool = false
    /// Interrupted ride waiting for a decision (preview only — saved on "Recover and save").
    @State var recoveryPreview: SessionSummary? = nil

    // ── Grace period: BT zerwane podczas nagrywania ──
    // Nagrywanie NIE jest przerywane — czekamy na powrót BT.
    // Po 1h: powiadomienie z pytaniem o zakończenie. Po 4h: auto-zapis.
    @State var btLostAt:            Date? = nil
    @State var lastTcpConnectAttempt: Date? = nil   // throttling auto-reconnectu TCP
    @State var btGraceNotified:     Bool  = false
    @State var showEndRouteAlert:   Bool  = false
    // Czy bieżące nagrywanie jest „przypięte do motocykla" (auto lub moto obecne
    // podczas nagrywania). Tylko takie sesje grace-pauzujemy przy utracie połączenia —
    // ręczne nagrywanie w trybie standalone (bez moto) NIE jest pauzowane.
    @State var recordingBikeTied:   Bool  = false
    // Jednorazowy setup — onAppear (na NavigationView) potrafi odpalić się >1×,
    // a drugie previewTimer.resume() = over-resume DispatchSource → crash.
    @State var didSetup:            Bool  = false
    // Użytkownik ręcznie zatrzymał sensory (przycisk Stop) — wtedy heartbeat ich
    // nie wznawia. Domyślnie false = sensory zawsze żywe. Nagrywanie i tak wymusza ON.
    @State var sensorsManuallyStopped: Bool = false
    let graceNotifySec: TimeInterval = 3600      // 1h → powiadomienie
    let graceAutoSaveSec: TimeInterval = 4 * 3600 // 4h → auto-zapis


    @State var spotifyClientID: String = ""

    /// Stan joysticka — ref-type żeby closure onEvent zawsze widziała aktualną wartość
    @StateObject var joyState = JoystickState()
    // Ustawienia TCP (można zmienić)
    @State var tcpHost = "192.168.10.2"
    @State var tcpPort = "7195"

    // UI
    @State var pickerBind: BindPick? = nil   // otwarta grafika wyboru przycisku
    // lastEvent przeniesiony do joyState.lastEvent

    @State var wifiSSID:     String? = nil
    @State var wifiPassword: String? = nil
    @State var wifiConnectStatus: String? = nil   // komunikat po próbie połączenia

    // Motyw: true = ciemny (domyślny), false = jasny
    @AppStorage("dashboardDark") var isDark: Bool = true
    @AppStorage("dashFont") var dashFontRaw: String = DashFont.rounded.rawValue
    @AppStorage("dashTheme") var dashThemeRaw: String = DashTheme.red.rawValue
    @AppStorage("dashAlerts") var dashAlertsOn: Bool = true
    @AppStorage("fallContact") var fallContact: String = ""
    /// Phone notifications on the dash (through the CAN board) — off unless switched on.
    @AppStorage("notifEnabled") var notifEnabled: Bool = false
    @AppStorage("notifMessagesOnly") var notifMessagesOnly: Bool = true
    @AppStorage("notifMuted") var notifMuted: Bool = false
    @State var notifDemoCount = 0
    @State var overlay = DashOverlay()
    /// Collects the data for every dash frame (stream and preview alike).
    @State var feed = DashFeed()

    /// Gdy ON — sensory (GPS + IMU) i zapis wyników tylko gdy BT jest aktywne.
    /// Domyślnie włączone. Wyłącz jeśli używasz apki bez motocykla.
    @AppStorage("requireBTForSensors") var requireBT: Bool = true

    /// Auto-nagrywanie trasy — start gdy BT aktywne, stop gdy BT odpada.
    @AppStorage("autoRecord") var autoRecord: Bool = true
    @AppStorage("skipIdlePoints") var skipIdlePoints: Bool = true

    /// Aktywny ekran dashboardu (0=klasyczny, 1=lean, 2=snake) — zapisany.
    @AppStorage("activeScreen") var activeScreen: Int = 0
    @AppStorage("ambientBG") var ambientBG: Bool = true
    @AppStorage("bikeLink") var bikeLinkOn: Bool = true
    // Domyślnie włączony: pierwsze jazdy mają same zostawić materiał do rozszyfrowania
    // szyny. Miejsce jest ograniczone limitem (BikeLinkManager.logQuotaBytes).
    @AppStorage("canRawLog") var canRawLog: Bool = true
    @AppStorage("bikeLean") var bikeLeanOn: Bool = true
    @AppStorage("bikeSpeed") var bikeSpeedOn: Bool = true
    @AppStorage("liveActivity") var liveActivityOn: Bool = true
    @State var showClearCodes = false
    @State var frameStats = FrameStats()
    @State var wifiWatch = WifiWatch()
    /// Ostatnio używany ekran nawigacji — udostępniony cel otwiera ten, a nie zawsze navClassic.
    @AppStorage("lastNavScreen") var lastNavScreen: Int = DashboardScreen.navClassic.rawValue
    /// Źródło zdjęć Wspomnień: "" = miks (wszystkie), inaczej localIdentifier albumu.
    @AppStorage("memoriesAlbumID") var memoriesAlbumID: String = ""
    /// Liczba ulubionych — do podpisu w pickerze (liczona razem z albumami).
    @State var favoritesCount: Int = 0
    @State var memoryAlbums: [MemoriesManager.AlbumInfo] = []
    @State var showAlbumPicker = false
    @State var showRiderMode = false
    /// Kolejność ekranów (CSV rawValues) — przestawiana drag&drop, zapisana lokalnie.
    @AppStorage("screenOrder") var screenOrderRaw: String = ""

    // Background task — trzyma proces żywy gdy app schodzi w tło
    @State var bgTaskID: UIBackgroundTaskIdentifier = .invalid

    // Podgląd dashboardu — renderowany przez własny timer (nie .onReceive)
    @State var dashboardImage: UIImage?
    let previewTimer = DispatchSource.makeTimerSource(queue: .main)

    /// Wersja z bundla (CFBundleShortVersionString ← MARKETING_VERSION). „v1.1.0".
    static var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        return "v\(v)"
    }

    /// Raport z poprzedniego crasha/Jetsam (jeśli był) — pokazywany kartą na górze.

    /// Ostrzeżenie gdy podpis apki zaraz wygaśnie (darmowe konto Apple = 7 dni).
    /// Lepiej zobaczyć to w garażu niż 300 km od domu.
    var expiryWarningCard: some View {
        let days = ProvisioningInfo.daysLeft ?? 0
        return VStack(alignment: .leading, spacing: 6) {
            Label(days < 0 ? String(localized: "Podpis aplikacji wygasł") : String(localized: "Podpis wygasa za \(days) dni"),
                  systemImage: "hourglass.bottomhalf.filled")
                .font(.headline).foregroundColor(.red)
            Text(days < 0
                 ? String(localized: "iOS przestanie uruchamiać apkę. Podłącz telefon do Maca i odśwież.")
                 : String(localized: "Darmowe konto Apple podpisuje apkę tylko na 7 dni. Odśwież PRZED wyjazdem."))
                .font(.caption).foregroundColor(.secondary)
            Text("Na Macu:  make refresh")
                .font(.system(size: 12, design: .monospaced))
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.systemGray5)).cornerRadius(6)
        }
        .padding()
        .background(Color.red.opacity(0.10))
        .overlay(RoundedRectangle(cornerRadius: AppStyle.cardRadius, style: .continuous).stroke(Color.red.opacity(0.35)))
        .clipShape(RoundedRectangle(cornerRadius: AppStyle.cardRadius, style: .continuous))
    }

    var body: some View {
        #if DEBUG
        let _ = ProcessInfo.processInfo.environment["PRINT_CHANGES"] != nil ? Self._printChanges() : ()
        #endif
        NavigationView {
            ScrollViewReader { proxy in
                ScrollView {
                    // Pod otwartymi ustawieniami ekranu głównego nie widać, a jego przeliczanie
                    // przy każdej zmianie danych dławiło przewijanie arkusza.
                    PausedWhileHidden(paused: showSettings) {
                    VStack(spacing: 14) {
                        appHeader
                        if ProvisioningInfo.isExpiringSoon { expiryWarningCard }

                        rideCard.id("ride")
                        if ridingNow { liveCard.id("live") }
                        heroCard.id("hero")
                        screenStrip.id("screens")
                        if activeScreen == DashboardScreen.performance.rawValue { perfCard }
                        if activeScreen == DashboardScreen.navigation.rawValue
                            || activeScreen == DashboardScreen.navClassic.rawValue { navCard }
                        if activeScreen == DashboardScreen.memories.rawValue { memoriesCard }
                        if activeScreen == DashboardScreen.custom.rawValue { customCard }
                        if activeScreen == DashboardScreen.video.rawValue {
                            VideoPlaylistCard(video: videoProvider)
                        }
                        lastRideCard.id("library")
                        musicCard
                        moreCard.id("settings")
                        if showLive, !ridingNow { liveCard.id("live") }

                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    }
                    .equatable()
                }
                .background(AppStyle.pageBackground)
                .onAppear {
                    #if DEBUG
                    if let anchor = ProcessInfo.processInfo.environment["UI_SCROLL"] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { proxy.scrollTo(anchor, anchor: .top) }
                    }
                    #endif
                }
            }
            // Własny nagłówek w treści zamiast systemowego paska.
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(isPresented: $showSettings) { settingsSheet }
            .onChange(of: showSettings) { _, open in
                AppActivity.isSettingsOpen = open
                if !open { renderDashboardPreview() }   // podgląd od razu aktualny po zamknięciu
            }
            .fullScreenCover(item: $sessionSummary)    { s in RideSheet(summary: s) }
            .fullScreenCover(isPresented: $showRiderMode) {
                RiderModeView(motion: motion, recorder: recorder) { summary in
                    sessionSummary = summary   // po STOP pokaż podsumowanie jak zwykle
                }
            }
            .sheet(item: $recoveryPreview) { preview in
                RecoveryPreviewView(summary: preview, onRecover: {
                    recoveryPreview = nil
                    if let recovered = recorder.recoverInterruptedSession() {
                        // after the sheet has gone — two presentations at once would clash
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { sessionSummary = recovered }
                    }
                }, onDiscard: {
                    recorder.clearInterruptedSession()
                    recoveryPreview = nil
                })
            }
            .alert("Zakończyć trasę?", isPresented: $showEndRouteAlert) {
                Button("Zakończ i zapisz") { finishCurrentRoute() }
                Button("Kontynuuj nagrywanie", role: .cancel) { }
            } message: {
                Text("Motocykl wyłączony od godziny, a trasa wciąż jest nagrywana. Zostanie automatycznie zapisana po 4 godzinach.")
            }
            .fullScreenCover(isPresented: $showLibrary) {
                RideLibraryView(storage: storage) { summary in
                    replay.load(summary)
                    replay.play()
                    // Pokaż odtwarzacz po krótkim opóźnieniu (sheet musi zniknąć najpierw)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showPlayer = true
                    }
                }
            }
            .fullScreenCover(isPresented: Binding(get: { fallAlarm.countdown != nil }, set: { _ in })) { FallAlarmView(alarm: fallAlarm) }
            .fullScreenCover(isPresented: $showLayoutEditor) {
                LayoutEditorView(theme: DashTheme(rawValue: dashThemeRaw) ?? .red, dark: isDark, font: DashFont(rawValue: dashFontRaw) ?? .rounded)
                    .onDisappear { setActiveScreen(activeScreen) }        // a map tile may have come or gone
            }
            .sheet(item: $routePlanner) { p in
                RoutePlannerView(planner: p, near: motion.lastLocationCoord) { startPlanned($0) }
            }
            .fileImporter(isPresented: $showGPXImport, allowedContentTypes: [UTType(importedAs: "com.topografix.gpx"), .xml]) { result in
                if case .success(let url) = result { openGPX(url) }
            }
            .onOpenURL { if $0.isFileURL { openGPX($0) } }
            .onReceive(NotificationCenter.default.publisher(for: RideAgain.name)) { n in
                guard let s = n.userInfo?["ride"] as? SessionSummary else { return }
                showPlayer = false; showLibrary = false; sessionSummary = nil
                routePlanner = RoutePlanner(line: RideDigest.stretches(s).flatMap { $0 }, name: n.userInfo?["title"] as? String ?? "",
                                            origin: motion.lastLocationCoord)
            }
            .fullScreenCover(isPresented: $showSegments) {
                SegmentsView(manager: segments) { if !motion.isActive { motion.start() } }
            }
            .fullScreenCover(isPresented: $showPlayer) {
                SessionPlayerView(replay: replay)
            }
        }
        .onAppear { setup() }
        // Digests for the library and statistics; the first pass waits until the app has settled.
        .onChange(of: storage.library) { rideDigests.refresh(storage.library) }
        .onChange(of: rideDigests.pending) { _, left in if left == nil { refreshWidget() } }
        .task {
            refreshWidget()
            try? await Task.sleep(for: .seconds(4))
            rideDigests.refresh(storage.library)
        }
        // Połączenie z motocyklem = BT aktywne LUB deska (TCP) połączona.
        // BT (iAP2) to w mySPIN głównie kanał handshake — po aktywacji deska jedzie
        // po WiFi/TCP, a BT bywa „nieaktywne" mimo normalnej jazdy. Dlatego stanem
        // połączenia steruje CIĄGŁY heartbeat (manageBikeConnection), a te onChange
        // odpalają tylko EDGE „właśnie się połączyłem" (auto-start nagrywania).
        // Auto-start jest na edge, żeby ręczny STOP nie był nadpisywany co sekundę.
        .onChange(of: bt.state) { newState in
            if newState.isActive { onBikeConnectedEdge() }
        }
        .onChange(of: session.tcpState) { newTcp in
            if newTcp.isConnected { onBikeConnectedEdge() }
        }
        // requireBT steruje tylko auto-nagrywaniem — sensory zostają żywe zawsze,
        // więc na zmianę toggla tylko upewniamy się, że motion działa.
        .onChange(of: requireBT) { _ in
            if !motion.isActive { motion.start() }
        }
        // ── Background task: trzyma app żywą gdy zminimalizowana ──
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            startBackgroundTask()
            refreshWidget()          // mileage after the ride
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            endBackgroundTask()
            motion.refreshOnForeground()   // CoreMotion mogło zasnąć w tle — wznów
            checkPendingSharedDestination()   // cel udostępniony z Apple Maps (share sheet)
        }
    }
}
