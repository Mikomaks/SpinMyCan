// JoystickState.swift
// Handlebar joystick: buttons, learn mode and what each press does.

import SwiftUI
import Combine

// MARK: — Cel wyboru przycisku (grafika d-pad)

struct BindPick: Identifiable {
    var id: String { bind }
    let bind: String     // "snake.up" lub "goto.<screen>.<slot>"
    let title: String
}

// MARK: — Akcje joysticka

/// Fizyczne przyciski joysticka motocykla — keyId odkryte z pcapng (type 67).
enum JoyButton: UInt8, CaseIterable {
    case up    = 0x1E   // 30
    case down  = 0x1F   // 31
    case left  = 0x20   // 32
    case right = 0x21   // 33
    case ok    = 0x0C   // 12
    case back  = 0x0E   // 14

    var label: String {
        switch self {
        case .up:    return String(localized: "Góra")
        case .down:  return String(localized: "Dół")
        case .left:  return String(localized: "Lewo")
        case .right: return String(localized: "Prawo")
        case .ok:    return "OK"
        case .back:  return "Back"
        }
    }
}

final class JoystickState: ObservableObject {
    @Published var lastKeyId:    Int        = -1
    @Published var lastEvent:    String     = "—"
    /// Monitor diagnostyczny — ostatnie surowe eventy.
    @Published var recentEvents: [String]   = []
    /// Learn-mode: id akcji/slotu którego uczymy się ("snake.up" lub "goto.<screen>.<slot>").
    @Published var listeningBinding: String? = nil
    /// Inkrementowane po zapisaniu bindu — wymusza odświeżenie UI (bindy są w UserDefaults).
    @Published var bindingsRevision: Int = 0

    // Referencje do sterowników — ustawiane raz w setup()
    weak var motion:  MotionManager?
    weak var spotify: SpotifyWebManager?
    weak var snake:   SnakeGame?
    weak var perf:    PerfMeter?
    weak var memories: MemoriesManager?
    weak var video:   VideoFrameProvider?

    /// Odczyt/zmiana aktywnego ekranu — wstrzykiwane z ContentView (closure nad @AppStorage).
    var currentScreen: () -> Int = { 0 }
    var setScreen:     (Int) -> Void = { _ in }   // bezwzględny indeks ekranu
    /// Przełączenie motywu deski (jasny/ciemny) — wstrzykiwane z ContentView.
    var toggleTheme:   () -> Void = { }

    /// Skrót do rzadko używanej zmiany motywu: ▲▼▲▼ (fizyczne przyciski) w ciągu 1,5 s.
    /// Na zwykłych ekranach ▲/▼ zmieniają ekran, więc te cztery wciśnięcia kończą się
    /// na tym samym ekranie, na którym zaczęto — zostaje tylko zmiana motywu.
    static let themeCombo: [UInt8] = [0x1E, 0x1F, 0x1E, 0x1F]
    static let themeComboWindow: TimeInterval = 1.5
    private var comboKeys: [(key: UInt8, t: TimeInterval)] = []

    /// Notuje wciśnięcie; true, gdy właśnie domknęło skrót zmiany motywu.
    func noteComboKey(_ key: UInt8, at t: TimeInterval) -> Bool {
        comboKeys.append((key, t))
        if comboKeys.count > Self.themeCombo.count { comboKeys.removeFirst(comboKeys.count - Self.themeCombo.count) }
        guard comboKeys.map(\.key) == Self.themeCombo,
              t - comboKeys[0].t <= Self.themeComboWindow else { return false }
        comboKeys.removeAll()
        return true
    }

    /// ▲▼ po kolejności ustawionej w apce („Kolejność”), nie po numerach ekranów —
    /// inaczej po przestawieniu kolejności joystick skakał „losowo”.
    private func cycleScreen(_ delta: Int) {
        let order = ContentView.orderedScreens(UserDefaults.standard.string(forKey: "screenOrder") ?? "")
        setScreen(Self.cycled(from: currentScreen(), delta: delta, order: order.map(\.rawValue)))
    }

    static func cycled(from current: Int, delta: Int, order: [Int]) -> Int {
        guard !order.isEmpty else { return current }
        let i = order.firstIndex(of: current) ?? 0
        let n = order.count
        return order[((i + delta) % n + n) % n]
    }

    /// Smart-previous: pierwsze wciśnięcie = restart utworu, drugie w ciągu 3s = poprzedni.
    private var lastPrevPress: Date = .distantPast
    private let prevDoubleWindow: TimeInterval = 3.0

    /// Double-click (zamiennik martwego Back / long-pressu — protokół nie daje pewnych
    /// eventów przytrzymania). Dwa wciśnięcia tego samego guzika < doubleWindow = akcja
    /// specjalna. Single jest odraczany o okno, żeby nie odpalał się razem z double.
    private var lastDblDown: Date = .distantPast
    private var pendingSingle: DispatchWorkItem? = nil
    private let doubleWindow: TimeInterval = 0.45

    /// Banner and quick menu on top of the dashboard — they get the keys first.
    var overlay: DashOverlay?
    /// Items of the quick menu right now, and what choosing one does — injected from ContentView.
    var quickItems: () -> [QuickItem] = { [] }
    var quickAction: (QuickItem.ID) -> Void = { _ in }
    /// Answer / reject the call shown in the banner.
    var callAction: (UInt32, Bool) -> Void = { _, _ in }

    private static let monitorFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f
    }()

    /// Wpis do monitora diagnostycznego (wołane też dla nieznanych pakietów).
    func logRaw(_ line: String) {
        let stamped = "\(Self.monitorFmt.string(from: Date()))  \(line)"
        recentEvents.insert(stamped, at: 0)
        if recentEvents.count > 12 { recentEvents.removeLast(recentEvents.count - 12) }
    }

    /// Obsługa pełnego eventu joysticka (type 67): diagnostyka + learn-mode + routing wg bindów.
    func handleEvent(_ ev: SoftkeyEvent) {
        let id = Int(ev.keyId)
        lastKeyId = id
        lastEvent = "Key \(id) act=\(ev.action) \(ev.isPressed ? "↓" : "↑")"
        logRaw("keyId=\(id) action=\(ev.action) \(ev.isPressed ? "↓ down" : "↑ up")  hex:\(ev.rawPayload.hex)")

        // Reagujemy na WCIŚNIĘCIE (down). Motocykl bywa nie wysyła „up", więc nie
        // opieramy niczego na puszczeniu.
        guard ev.isPressed else { return }

        // Skrót zmiany motywu. Czwarte wciśnięcie dalej robi swoje (▼ wraca na ekran startowy).
        if noteComboKey(ev.keyId, at: ProcessInfo.processInfo.systemUptime) {
            logRaw("🎨 ▲▼▲▼ — zmiana motywu deski")
            toggleTheme()
        }

        let screenRaw = currentScreen()
        let screen = DashboardScreen(rawValue: screenRaw) ?? .classic

        // Notification banner and quick menu take their keys before the screen does.
        if let overlay {
            let items = quickItems()
            let uptime = ProcessInfo.processInfo.systemUptime
            switch overlay.key(ev.keyId, itemCount: items.count, at: uptime) {
            case .consumed:
                pendingSingle?.cancel(); pendingSingle = nil
                return
            case .activate(let i):
                pendingSingle?.cancel(); pendingSingle = nil
                logRaw("⚙️ quick menu: \(items[i].label)")
                if items[i].closes { overlay.closeMenu(at: uptime) }
                quickAction(items[i].id)
                return
            case .call(let uid, let accept):
                pendingSingle?.cancel(); pendingSingle = nil
                logRaw(accept ? "📞 call: answer" : "📞 call: reject")
                callAction(uid, accept)
                return
            case .pass:
                break
            }
        }

        // ── Double-click on the assigned key → quick menu (every screen) ──
        if let overlay, ev.keyId == KeyBindings.doubleKey(screen: screenRaw) {
            let now = Date()
            if now.timeIntervalSince(lastDblDown) < doubleWindow {
                // Second click → open the menu, drop the postponed single action.
                pendingSingle?.cancel(); pendingSingle = nil
                lastDblDown = .distantPast
                overlay.openMenu(at: ProcessInfo.processInfo.systemUptime)
            } else {
                // Pierwsze kliknięcie → odrocz normalną akcję guzika o okno double.
                lastDblDown = now
                let work = DispatchWorkItem { [weak self] in
                    self?.runSingle(ev.keyId, screen: screen, screenRaw: screenRaw)
                }
                pendingSingle = work
                DispatchQueue.main.asyncAfter(deadline: .now() + doubleWindow, execute: work)
            }
            return
        }

        runSingle(ev.keyId, screen: screen, screenRaw: screenRaw)
    }

    /// Pojedyncze wciśnięcie: slot „Przejdź do" (priorytet) albo akcja ekranu.
    private func runSingle(_ keyId: UInt8, screen: DashboardScreen, screenRaw: Int) {
        if let target = KeyBindings.gotoTarget(forKey: keyId, screen: screenRaw) {
            setScreen(target)
            return
        }
        if let actionId = KeyBindings.actionId(forKey: keyId, screen: screen) {
            execute(actionId)
        }
    }

    /// Wykonuje akcję po jej stabilnym id.
    private func execute(_ actionId: String) {
        switch actionId {
        // Muzyka
        case "classic.prev":
            let now = Date()
            if now.timeIntervalSince(lastPrevPress) < prevDoubleWindow {
                spotify?.previousTrack(); lastPrevPress = .distantPast
            } else {
                spotify?.seekToStart(); lastPrevPress = now
            }
        case "classic.next", "disco.next":           spotify?.nextTrack()
        case "classic.playpause", "disco.playpause": spotify?.togglePlayPause()
        case "disco.prev":
            let now = Date()
            if now.timeIntervalSince(lastPrevPress) < prevDoubleWindow {
                spotify?.previousTrack(); lastPrevPress = .distantPast
            } else {
                spotify?.seekToStart(); lastPrevPress = now
            }

        // Kalibracja
        case "classic.calibrate", "lean.calibrate": motion?.startCalibration()

        // Przełączanie ekranów
        case "classic.screenPrev", "lean.screenPrev", "nav.screenPrev", "perf.screenPrev", "video.screenPrev", "navc.screenPrev", "disco.screenPrev", "mem.screenPrev", "hack.screenPrev": cycleScreen(-1)
        case "classic.screenNext", "lean.screenNext", "nav.screenNext", "perf.screenNext", "video.screenNext", "navc.screenNext", "disco.screenNext", "mem.screenNext", "hack.screenNext": cycleScreen(+1)

        // Wspomnienia — ręczna zmiana zdjęcia
        case "mem.next": memories?.manualNext()
        case "mem.prev": memories?.manualPrev()

        // Wideo
        case "video.back":      video?.seek(by: -VideoFrameProvider.seekStep)
        case "video.forward":   video?.seek(by: VideoFrameProvider.seekStep)
        case "video.playpause": video?.togglePause()

        // Pomiary
        case "perf.reset": perf?.resetCurrent()

        // Snake
        case "snake.up":      snake?.turn((0, -1))
        case "snake.down":    snake?.turn((0,  1))
        case "snake.left":    snake?.turn((-1, 0))
        case "snake.right":   snake?.turn(( 1, 0))
        case "snake.restart": snake?.okPressed()


        default: break
        }
    }
}
