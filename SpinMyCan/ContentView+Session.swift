// ContentView+Session.swift
// Everything that is not a view: setup, dash preview, screens, connection upkeep, ending a ride.
// (State lives in ContentView.swift; these are its extensions, split by area.)

import SwiftUI
import UIKit
import CoreLocation
import MapKit
import WebKit

extension ContentView {

    /// Odczytuje cel udostępniony z Apple Maps przez Share Extension (App Group)
    /// i startuje nawigację 1:1. Rozszerzenie zapisuje albo gotowe współrzędne
    /// (z MKMapItem / starego linku ?ll=…), albo surowy krótki link maps.apple/p/…,
    /// który NavManager rozwiązuje przez sieć. No-op gdy nic nie czeka.
    func checkPendingSharedDestination() {
        guard let d = UserDefaults(suiteName: "group.com.mikomaks.spinmycan") else { return }
        let lat  = d.object(forKey: "pendingDestLat") as? Double
        let lon  = d.object(forKey: "pendingDestLon") as? Double
        let link = d.string(forKey: "pendingDestLink")
        let name = d.string(forKey: "pendingDestName")
        guard lat != nil || link != nil else { return }
        // Wyczyść od razu, żeby nie odpalać wielokrotnie.
        ["pendingDestLat", "pendingDestLon", "pendingDestLink", "pendingDestName", "pendingDestTime"]
            .forEach { d.removeObject(forKey: $0) }

        if let lat, let lon, abs(lat) <= 90, abs(lon) <= 180, lat != 0 || lon != 0 {
            navManager.navigateToSharedLink("https://maps.apple.com/?ll=\(lat),\(lon)",
                                            name: name, from: motion.lastLocationCoord)
        } else if let link {
            navManager.navigateToSharedLink(link, name: name, from: motion.lastLocationCoord)
        } else {
            return
        }
        // Wspólny mechanizm obu ekranów nawigacji: jeśli już jesteś na którymś —
        // zostań na nim; inaczej otwórz ostatnio używany ekran nawigacji.
        if activeScreen != DashboardScreen.navigation.rawValue
            && activeScreen != DashboardScreen.navClassic.rawValue {
            setActiveScreen(lastNavScreen)
        }
    }

    /// A quick menu item chosen with the joystick.
    func runQuickAction(_ id: QuickItem.ID) {
        switch id {
        case .theme:     setDashTheme(dark: !isDark)
        case .font:
            let f: DashFont = (DashFont(rawValue: dashFontRaw) ?? .rounded) == .rounded ? .pixel : .rounded
            dashFontRaw = f.rawValue
            renderer.dashFont = f
        case .palette:
            let all = DashTheme.allCases, i = all.firstIndex(of: DashTheme(rawValue: dashThemeRaw) ?? .red) ?? 0
            dashThemeRaw = all[(i + 1) % all.count].rawValue
        case .mute:      notifMuted.toggle()
        case .ambient:   ambientBG.toggle()
        case .calibrate: motion.startCalibration()
        case .nextVideo: videoProvider.next()
        case .exitGame:  setActiveScreen(DashboardScreen.classic.rawValue)
        case .endNavigation: navManager.stop()
        }
        renderDashboardPreview()
    }

    /// Once a second: is there anything the rider should know about?
    func checkAlerts() {
        let b = bikeLink.snapshot().flatMap { $0.simulated ? nil : $0 }
        if let km = b?.odometer { Odometer().note(km) }
        let device = UIDevice.current
        if !device.isBatteryMonitoringEnabled { device.isBatteryMonitoringEnabled = true }
        let input = DashAlerts.Input(coolantC: b?.coolantC, airC: b?.airC ?? weather.temperatureC, speedKmh: motion.speedKmh,
                                     engineRunning: (b?.rpm ?? 0) > 0, codes: bikeLink.passiveCodes(), tyres: tyres.snapshot(),
                                     phoneBattery: device.batteryLevel >= 0 ? Double(device.batteryLevel) : nil,
                                     phoneCharging: device.batteryState == .charging || device.batteryState == .full)
        for n in alerts.update(input) { overlay.post(n, at: ProcessInfo.processInfo.systemUptime, force: true) }
    }

    /// Whether the screen shows the live map (it costs battery and data, so it runs only then).
    static func usesMap(_ screen: Int) -> Bool {
        switch DashboardScreen(rawValue: screen) {
        case .navigation, .navClassic: return true
        case .custom: return CustomLayout.load().tiles.contains { $0.kind == .map }
        default: return false
        }
    }

    func setDashTheme(dark: Bool) {
        isDark = dark
        renderer.isDarkMode = dark
        renderDashboardPreview()   // natychmiast, bez czekania na timer
    }

    /// Stan jazdy dla Live Activity — te same źródła co deska (CAN, gdy płynie; inaczej telefon).
    func updateLiveActivity() {
        let snap = bikeLink.snapshot()
        let can = snap.map { $0.engineFresh && !$0.simulated } ?? false
        let records = motion.liveMax
        let state = RideActivityAttributes.ContentState(
            speedKmh: Int((bikeLink.wheelSpeedKmh() ?? max(0, motion.speedKmh)).rounded()),
            gear: can && snap?.gearInTransit == false ? snap?.gear : nil,
            rpm: can ? snap?.rpm : nil,
            coolantC: snap?.coolantC.map { Int($0.rounded()) },
            leanDeg: Int((bikeLink.leanDeg() ?? motion.liveLeanDeg).rounded()),
            maxLeft: Int(records.left.rounded()),
            maxRight: Int(records.right.rounded()),
            dashConnected: session.tcpState.isConnected,
            canConnected: can)
        RideLiveActivityManager.shared.sync(enabled: liveActivityOn, state: state)
    }

    // MARK: — Render podglądu dashboardu    // MARK: — Render podglądu dashboardu

    func renderDashboardPreview() {
        // GDY TRANSMISJA ISTNIEJE: podgląd = dokładnie ta sama klatka JPEG, którą
        // dostaje wyświetlacz motocykla. Zero rozjazdu render-w-apce ↔ ekran.
        if session.tcpState.isConnected, let f = session.lastSentFrame, let img = UIImage(data: f) {
            dashboardImage = img
            return
        }
        // Not streaming → draw it here, with the same data the dash would get.
        renderer.isDarkMode = isDark
        let screen = feed.fill(renderer)
        if screen == .video, let f = videoProvider.currentFrame(), let img = UIImage(data: f) {
            dashboardImage = img
            return
        }
        dashboardImage = renderer.renderImage()
    }

    // MARK: — Ekrany dashboardu

    /// Ustawia aktywny ekran + zarządza cyklem życia gry Snake i mapy.
    func setActiveScreen(_ idx: Int) {
        activeScreen = idx
        if idx == DashboardScreen.snake.rawValue { snakeGame.start() } else { snakeGame.stop() }
        // The map runs on the navigation screens and on "My dash" when it has a map tile.
        if Self.usesMap(idx) {
            if idx != DashboardScreen.custom.rawValue { lastNavScreen = idx }   // a shared destination comes back to this one
            mapSnap.dark = isDark
            mapSnap.start()
        } else {
            mapSnap.stop()
        }
        // Ekran wideo: odtwarzanie tylko gdy wybrany. Klatki idą zwykłą drogą (na prośbę motocykla).
        if idx == DashboardScreen.video.rawValue {
            videoProvider.start()
        } else {
            videoProvider.stop()
        }
        // Terminal CAN: surowe ramki z płytki tylko, gdy ekran wybrany.
        bikeLink.setHackerActive(idx == DashboardScreen.hacker.rawValue)
        // Wspomnienia: ładuj zdjęcia tylko gdy ekran aktywny (oszczędza pamięć/sieć).
        if idx == DashboardScreen.memories.rawValue { memories.start() } else { memories.stop() }
        renderDashboardPreview()   // natychmiastowy refresh podglądu
    }

    // MARK: — Background task

    func startBackgroundTask() {
        guard bgTaskID == .invalid else { return }
        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "SpinMyCan.FrameSend") {
            // Expiry handler — iOS daje zazwyczaj ~30s, ale z location mode działa dłużej
            self.endBackgroundTask()
        }
    }

    func endBackgroundTask() {
        guard bgTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTaskID)
        bgTaskID = .invalid
    }

    // MARK: — Setup

    /// Jednorazowo (v1.16.1): sprząta po teście YouTube z 25.10 (YouTubeProbe, usunięty) —
    /// klatki testowe i pamięć podręczna przeglądarki z filmem (~40 MB). Apka nie używa
    /// WKWebView (logowanie Spotify idzie przez ASWebAuthenticationSession, osobny magazyn).
    func removeYouTubeTestLeftovers() {
        let key = "cleanup.youtubeProbe"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        for url in [docs.appendingPathComponent("yttest"),
                    caches.appendingPathComponent("WebKit"),
                    fm.temporaryDirectory.appendingPathComponent("WebKit")] {
            try? fm.removeItem(at: url)
        }
        WKWebsiteDataStore.default().removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
                                                modifiedSince: .distantPast) {
            UserDefaults.standard.set(true, forKey: key)
        }
    }

    func setup() {
        guard !didSetup else { return }   // idempotentnie — chroni przed over-resume timera
        didSetup = true
        removeYouTubeTestLeftovers()
        bikeLink.pruneOldLogs()
        KeyBindings.clearShortcutsOnce()
        RouteCloudSync.shared.sync()
        #if DEBUG
        runDebugHooks()
        #endif
        CrashReporter.startHeartbeat()   // ślad życia + footprint pamięci (diagnostyka Jetsam)
        AppActivity.install()            // pierwszy plan / tło — od tego zależy tempo odświeżania interfejsu
        feed.connect(motion: motion, bike: bikeLink, nav: navManager, map: mapSnap, weather: weather,
                     segments: segments, recorder: recorder, nowPlaying: nowPlaying, spotify: spotify,
                     lyrics: lyrics, memories: memories, snake: snakeGame, perf: perfMeter,
                     video: videoProvider, overlay: overlay, tyres: tyres)
        // Ustaw motyw na starcie
        renderer.isDarkMode = isDark
        renderer.dashFont = DashFont(rawValue: dashFontRaw) ?? .rounded

        // Powiadomienia — pytanie o zakończenie trasy po grace period
        #if DEBUG
        // Zrzuty ekranu w symulatorze: systemowe pytanie o powiadomienia zasłaniałoby widok.
        let quietUI = ProcessInfo.processInfo.environment["UI_DEMO"] != nil
        #else
        let quietUI = false
        #endif
        if !quietUI { NotificationManager.shared.setup() }
        NotificationManager.shared.onEndRouteRequested = {
            finishCurrentRoute()
        }

        // Auto-start BT — nie trzeba klikać ręcznie przy każdym uruchomieniu
        bt.start()

        // Sensory telefonu (GPS + IMU) — ZAWSZE aktywne gdy app otwarta. To żywy
        // dashboard: wskaźniki (lean/prędkość/G) mają pokazywać na bieżąco niezależnie
        // od BT. requireBT steruje tylko AUTO-NAGRYWANIEM, nie wyświetlaniem sensorów.
        // Przechył: czujnik motocykla, gdy mostek CAN podaje świeży kąt; inaczej telefon.
        // Musi być ustawione przed startem IMU.
        bikeLink.setUseBikeLean(bikeLeanOn)
        bikeLink.setUseWheelSpeed(bikeSpeedOn)
        motion.externalLean = { [weak bikeLink] in bikeLink?.leanDeg() }
        motion.start()
        nowPlaying.start()

        // Mostek CAN→BLE: łączy się sam, gdy płytka dostanie zasilanie z zapłonem.
        // Do logu idzie przechył z TELEFONU — punkt odniesienia niezależny od motocykla.
        ContentView.nowPlayingRef = nowPlaying
        ContentView.spotifyRef = spotify
        bikeLink.phoneSample = { [weak motion, weak weather] in
            guard let m = motion else { return nil }
            let c = m.lastLocationCoord
            return PhoneSample(speedKmh: m.speedKmh, leanDeg: m.livePhoneLeanDeg, gForce: m.liveGForce,
                               lat: c?.latitude, lon: c?.longitude, altitudeM: m.altitudeM,
                               headingDeg: m.headingDeg, gpsAccuracy: m.gpsAccuracy,
                               temperatureC: weather?.temperatureC)
        }
        bikeLink.setLogging(canRawLog)
        if bikeLinkOn { bikeLink.start() }
        #if DEBUG
        // Próba obciążenia: sztuczne czujniki i telemetria jak w jeździe (pomiar zużycia procesora).
        if ProcessInfo.processInfo.environment["LOAD_TEST"] != nil {
            motion.debugStartLoad()
            bikeLink.debugStartLoad()
        }
        // Skrót zmiany motywu z joysticka: ▲▼▲▼ wstrzyknięte jak z motocykla.
        if ProcessInfo.processInfo.environment["JOY_COMBO"] != nil {
            let js = joyState
            for (i, key) in JoystickState.themeCombo.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(i) * 0.25) {
                    js.handleEvent(SoftkeyEvent(keyId: key, action: 1, rawPayload: Data()))
                }
            }
        }
        // Test aktualizacji płytki bez dotykania telefonu: po połączeniu startuje sama.
        if ProcessInfo.processInfo.environment["OTA_AUTOSTART"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak bikeLink] in
                guard let b = bikeLink, b.updateSupported,
                      (b.live?.fwVersion ?? 0) != BikeLinkManager.currentFirmware else { return }
                b.startFirmwareUpdate()
            }
        }
        #endif

        // Sprawdź czy jest przerwana sesja do odzyskania (crash / iOS kill)
        if recorder.hasInterruptedSession {
            if let preview = recorder.previewInterruptedSession() {
                recoveryPreview = preview
            } else {
                recorder.clearInterruptedSession()     // unreadable or empty — nothing to recover
            }
        }

        // Cel udostępniony z Apple Maps (share sheet) przed uruchomieniem apki
        checkPendingSharedDestination()

        // Spotify Web API — auto-connect jeśli mamy zapisany token
        spotifyClientID = spotify.clientID
        spotify.tryAutoConnect()

        // Timer podglądu — 1Hz. Handler jest ustawiany NIŻEJ (po recorderze)
        // żeby snapshots danych recoreder'a i renderDashboardPreview() były w jednym callbacku.
        previewTimer.schedule(deadline: .now() + 0.1, repeating: 1.0, leeway: .milliseconds(200))

        // Frame provider — każde wywołanie aktualizuje renderer danymi z telefonu
        // i zwraca JPEG 864×320 wysyłany na wyświetlacz motocykla (15 fps)
        // Straight from the threads that produce the data — the dash must not wait for the main thread.
        session.frameProvider = { [feed, weak renderer] in renderer.flatMap { feed.streamFrame($0) } }

        // Gdy BT mówi że WiFi motocykla jest gotowe — pokaż kredentiale
        // Dziennik zdarzeń połączenia (canlogs/link_*.csv, wiersze E): co puściło pierwsze,
        // gdy deska nagle się rozłącza — Bluetooth z motocyklem, WiFi czy samo TCP.
        let linkEvent: (String, String) -> Void = { [weak bikeLink] source, text in
            let clean = text.replacingOccurrences(of: ",", with: ";").replacingOccurrences(of: "\n", with: " ")
            bikeLink?.logLink(String(format: "E,%.1f,%@,%@", Date().timeIntervalSince1970, source, clean))
        }
        bt.onEvent = { linkEvent("bt", $0) }
        session.onLog = { linkEvent("tcp", $0) }
        wifiWatch.start { linkEvent("wifi", $0) }

        bt.onWlanReady = { ssid, password in
            self.wifiSSID     = ssid
            self.wifiPassword = password
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
                guard let port = UInt16(self.tcpPort) else { return }
                self.session.connect(host: self.tcpHost, port: port)
            }
        }

        // Joystick — strong capture (brak retain cycle: joyState nie trzyma session)
        joyState.motion  = motion
        joyState.spotify = spotify
        joyState.snake   = snakeGame
        joyState.perf    = perfMeter
        joyState.memories = memories
        joyState.video    = videoProvider
        joyState.currentScreen = { UserDefaults.standard.integer(forKey: "activeScreen") }
        joyState.setScreen     = { idx in
            DispatchQueue.main.async { self.setActiveScreen(idx) }
        }
        joyState.toggleTheme   = {
            DispatchQueue.main.async { self.setDashTheme(dark: !self.isDark) }
        }
        // Notification banner and quick menu
        joyState.overlay = overlay
        joyState.quickItems = { [weak navManager] in
            QuickMenu.items(.current(screen: UserDefaults.standard.integer(forKey: "activeScreen"),
                                     navigating: navManager?.isActive ?? false))
        }
        joyState.quickAction = { id in
            DispatchQueue.main.async { self.runQuickAction(id) }
        }
        let fall = fallAlarm
        fall.overlay = overlay
        fall.lean = { [weak bikeLink] in bikeLink?.leanDeg() }
        fall.speedKmh = { [weak motion] in motion?.speedKmh ?? 0 }
        fall.location = { [weak motion] in motion?.lastLocationCoord }
        fall.start()
        tyres.start()
        joyState.callAction = { [weak bikeLink] uid, accept in
            if uid == FallAlarm.bannerID { DispatchQueue.main.async { fall.cancel() }; return }
            if !DashNotification.isDemo(uid) { bikeLink?.callAction(uid: uid, accept: accept) }
        }
        bikeLink.onNotificationPost = { [overlay] n in overlay.post(n, at: ProcessInfo.processInfo.systemUptime) }
        bikeLink.onNotificationRemove = { [overlay] uid in overlay.remove(uid: uid, at: ProcessInfo.processInfo.systemUptime) }
        bikeLink.setNotifications(enabled: notifEnabled, messagesOnly: notifMessagesOnly)
        // Mapa nawigacji — czyta GPS/heading z MotionManager + trasa z NavManager
        mapSnap.motion = motion
        mapSnap.nav    = navManager
        // Miernik osiągów — karmiony prędkością z GPS (czas fixu)
        motion.onSpeedUpdate = { [weak perfMeter] kmh, t in
            perfMeter?.feed(speedKmh: kmh, at: t)
        }
        // A saved screen that no longer exists (e.g. the removed Sudoku) falls back to the classic one.
        if DashboardScreen(rawValue: activeScreen) == nil { activeScreen = DashboardScreen.classic.rawValue }
        // Uruchom odpowiedni ekran od razu po starcie
        if activeScreen == DashboardScreen.snake.rawValue { snakeGame.start() }
        if Self.usesMap(activeScreen) { mapSnap.dark = isDark; mapSnap.start() }
        if activeScreen == DashboardScreen.video.rawValue { videoProvider.start() }
        if activeScreen == DashboardScreen.memories.rawValue { memories.start() }
        if activeScreen == DashboardScreen.hacker.rawValue { bikeLink.setHackerActive(true) }
        let js = joyState   // lokalna referencja dla closure
        session.onSoftkeyPressed = { ev in
            js.handleEvent(ev)
        }
        // Diagnostyka Fazy 1: nieznane pakiety też trafiają do monitora joysticka
        session.onUnknownPacket = { type, hex in
            DispatchQueue.main.async { js.logRaw("❓ nieznany type=\(type)  hex:\(hex)") }
        }

        // ── Auto night mode ──────────────────────────────────────────────
        // Motocykl wysyła IS_NIGHT (0x00000003) gdy zapali się światło drogowe.
        // Automatycznie przełączamy motyw dashboardu (bez dotykania telefonu).
        // ContentView to struct — nie używamy [weak self], zamiast tego silne referencje
        // do konkretnych StateObject (renderer jest klasą — można weak).
        let rend = renderer
        session.onIsNightChanged = { [weak rend] isNight in
            rend?.isDarkMode = isNight
            // isDark @AppStorage aktualizujemy przez DispatchQueue.main bo @AppStorage wymaga main
            DispatchQueue.main.async {
                UserDefaults.standard.set(isNight, forKey: "dashboardDark")
            }
        }

        // ── Adaptive JPEG quality ─────────────────────────────────────────
        // RTT < 30ms  → podnosimy jakość (do FrameRenderer.maxStreamQuality)
        // RTT > 80ms  → obniżamy jakość (min 0.40) — mniejszy pakiet = niższa latency
        // (zakres dla klatki 864×320; przy dawnej potrójnej skali było 0.20–0.65)
        // Hystereza: zmiana co max ±0.02 na krok wzwyż, ±0.05 w dół (szybsza reakcja na lag)
        session.onFrameRTT = { [weak renderer] rtt in
            guard let r = renderer else { return }
            frameStats.add(rtt)
            let q = r.jpegQuality
            if rtt < 0.030 && q < FrameRenderer.maxStreamQuality {
                r.jpegQuality = min(FrameRenderer.maxStreamQuality, q + 0.02)
            } else if rtt > 0.080 && q > 0.40 {
                r.jpegQuality = max(0.40, q - 0.05)
            }
        }

        // ── Heartbeat 1Hz: zarządzanie połączeniem + snapshot danych dla recorder'a ──
        // Recorder ma własny timer 1s do zapisu punktów, a my co 1s wstrzykujemy mu
        // świeże wartości z motion (thread-safe przez publiczne properties).
        let rec = recorder
        let mot = motion
        // [self] — bezpieczne dla struct: @StateObject/@State property wrappers trzymają
        // swoje storage w HeapStorage, kopia struct'u nadal adresuje ten sam box.
        previewTimer.setEventHandler { [self] in
            // ── Ciągłe zarządzanie połączeniem z motocyklem (1Hz heartbeat) ──
            // Jedno źródło prawdy zamiast kruchych event'ów BT/TCP → brak zawieszeń
            // w stanie „paused". Heartbeat działa dopóki app żyje (GPS trzyma ją w tle).
            manageBikeConnection()
            autoConnectTCPIfNeeded()   // ciągły reconnect przesyłu (nie tylko raz z onWlanReady)

            // Snapshot danych dla recorder'a (1Hz)
            rec.isBikeConnected    = isOnBike   // postój z moto (światła) → zapisuj; bez moto → pomiń
            rec.latestSpeed        = mot.speedKmh
            // Do CSV idzie kąt WYGŁADZONY (mediana 0.5s) — surowy potrafił złapać
            // chwilowy spike z wraparoundu Eulera i zapisać fałszywe 60°+.
            rec.latestLean         = mot.leanSmoothedDeg
            let records = mot.liveMax
            rec.latestMaxLeanLeft  = records.left
            rec.latestMaxLeanRight = records.right
            rec.latestGforce    = mot.liveGForce
            if let coord = mot.lastLocationCoord {
                rec.latestLatitude  = coord.latitude
                rec.latestLongitude = coord.longitude
                // Weather refresh — fetcher sam pilnuje cache (15 min lub > 5 km od ostatniego)
                weather.updateIfNeeded(at: coord)
                navManager.update(location: coord, accuracy: mot.gpsAccuracy, speedKmh: mot.speedKmh)

                // Pogoda na trasie: z nawigacją próbkujemy trasę (krok ≥10 km, do 14 punktów,
                // czyli cała trasa do ~130 km albo rzadziej przy dłuższej), bez — bieżące miejsce.
                let nav = navManager
                let remaining = nav.remainingDistance
                weather.updateAheadIfNeeded(
                    at: coord,
                    routeKey: nav.isActive ? "nav|\(nav.destinationName)" : "free",
                    route: { nav.isActive
                        ? nav.pointsAhead(from: coord, stepM: max(10_000, min(remaining, 300_000) / 13), maxCount: 14)
                        : ([], false) },
                    speedMS: nav.cruiseSpeedMS, navRemaining: remaining)

                // Odcinki: czas liczymy ze znacznika fixa GPS, nie z chwili heartbeatu.
                segments.ingest(coord: coord, speedKmh: mot.speedKmh, leanDeg: mot.leanSmoothedDeg,
                                accuracy: mot.gpsAccuracy, time: mot.lastLocationTime ?? Date())
            }
            rec.latestAltitude  = mot.altitudeM
            rec.latestHeading   = mot.headingDeg
            bikeLink.feedGPS(kmh: mot.speedKmh, accuracy: mot.gpsAccuracy)   // uczy przelicznik prędkości z koła
            // Dziennik łącza: jak szła wysyłka klatek na wyświetlacz w ostatniej sekundzie.
            if session.tcpState.isConnected {
                let f = frameStats.take(sent: session.framesSent, dropped: session.framesDropped)
                bikeLink.logLink(String(format: "F,%.1f,%d,%d,%.0f,%.0f,%d,%.2f,%.1f", Date().timeIntervalSince1970,
                                        f.sent, f.dropped, f.rttAvg * 1000, f.rttMax * 1000, session.frameSkipFactor,
                                        renderer.jpegQuality, Double(session.lastSentFrame?.count ?? 0) / 1024))
            }
            rec.latestTrack = Self.playingTrack()
            bikeLink.setPlayingTrack(Self.playingTrackLabel())
            if let b = bikeLink.snapshot(), b.engineFresh, !b.simulated {
                rec.latestEngine = (b.rpm, b.gear, b.throttle10)
            } else {
                rec.latestEngine = nil
            }
            if dashAlertsOn { checkAlerts() }
            // Dynamic Island / ekran blokady: nasze logo i jazda na żywo (co najwyżej co 2 s)
            updateLiveActivity()
            // Render podglądu w UI — tylko gdy ktoś może go zobaczyć (ustawienia go zasłaniają)
            if (AppActivity.isForeground && !AppActivity.isSettingsOpen) || AppActivity.legacyRates { renderDashboardPreview() }
        }
        previewTimer.resume()
    }

    // MARK: — Zakończenie trasy (grace period / ręczne / 4h auto)

    /// Czy jesteśmy „na motocyklu": BT aktywne LUB deska (TCP) połączona.
    var isOnBike: Bool { bt.state.isActive || session.tcpState.isConnected }

    /// CIĄGŁY (1Hz) auto-reconnect przesyłu. Wcześniej TCP startował TYLKO raz —
    /// z `onWlanReady` po handshake BT. Jak deska odpadła/wróciła albo WiFi telefonu
    /// dołączyło się z opóźnieniem, przesył się nie wznawiał („BT jest, a nic nie leci").
    /// Teraz: dopóki BT sesja żyje (WiFi motocykla powinno być), a TCP nie jest połączone,
    /// próbujemy połączyć co 5s. connect() jest idempotentne (no-op gdy już łączy/gra),
    /// a nieudana próba (WiFi jeszcze nie dołączone) po prostu ponowi się za 5s.
    func autoConnectTCPIfNeeded() {
        // Watchdogi obu warstw — ani handshake BT, ani TCP nie mają własnych timeoutów,
        // więc bez tego potrafią wisieć w nieskończoność (BT: „WiFi się nie odpala",
        // TCP: „stuck 1/7"). Każdy postęp resetuje ich liczniki.
        bt.checkStalledHandshake()
        session.checkStalledConnection()

        guard bt.state.isActive else { return }        // tylko gdy deska po BT gotowa
        switch session.tcpState {
        case .idle, .disconnected, .failed:
            let now = Date()
            if let last = lastTcpConnectAttempt, now.timeIntervalSince(last) < 5 { return }
            lastTcpConnectAttempt = now
            if let port = UInt16(tcpPort) { session.connect(host: tcpHost, port: port) }
        default:
            break   // connecting / handshaking / connected — czekaj
        }
    }

    /// EDGE: właśnie połączono z motocyklem → wyczyść grace, sensory ON,
    /// auto-start nagrywania (raz, na krawędzi — nie nadpisuje ręcznego STOP).
    func onBikeConnectedEdge() {
        btLostAt = nil
        if btGraceNotified {
            btGraceNotified = false
            NotificationManager.shared.clearGraceNotification()
        }
        if recorder.isRecording && recorder.isPaused {
            recorder.resume()
            recordingBikeTied = true
        } else if autoRecord && !recorder.isRecording {
            recorder.start()
            recordingBikeTied = true
        }
    }

    /// CIĄGŁE (1Hz): sensory zawsze żywe; pauza/wznowienie nagrywania wg realnego
    /// stanu połączenia. Bez auto-startu (żeby ręczny STOP przetrwał). Odporne na
    /// kruche kolejności event'ów BT/TCP — nic się nie zawiesza w „paused".
    func manageBikeConnection() {
        // Sensory żywe gdy app otwarta (wskaźniki na bieżąco), chyba że user je ręcznie
        // zatrzymał. Nagrywanie ma priorytet — zawsze wymusza sensory ON.
        if !motion.isActive && (!sensorsManuallyStopped || recorder.isRecording) {
            motion.start()
        }
        // Nie nagrywamy: nic więcej do zrobienia (wyzeruj przypięcie do moto).
        guard recorder.isRecording else {
            recordingBikeTied = false
            return
        }
        if isOnBike {
            recordingBikeTied = true          // moto obecne → to sesja motocyklowa
            if btLostAt != nil { btLostAt = nil }
            if recorder.isPaused { recorder.resume() }
        } else if recordingBikeTied {
            // Sesja motocyklowa, ale moto zniknęło → grace period.
            // GPS zostaje włączony (trzyma app żywą), pauzujemy tylko punkty.
            if btLostAt == nil { btLostAt = Date() }
            if !recorder.isPaused { recorder.pause() }
            let elapsed = Date().timeIntervalSince(btLostAt!)
            if elapsed >= graceAutoSaveSec {
                finishCurrentRoute()
            } else if elapsed >= graceNotifySec && !btGraceNotified {
                btGraceNotified = true
                NotificationManager.shared.sendGracePeriodNotification()
                showEndRouteAlert = true
            }
        }
        // else: ręczne nagrywanie standalone (bez moto) → NIE pauzujemy, leci dalej.
    }

    /// Finalizuje aktualnie nagrywaną trasę, zapisuje do biblioteki i czyści grace period.
    func finishCurrentRoute() {
        if recorder.isRecording, let summary = recorder.stop() {
            sessionSummary = summary
        }
        btLostAt = nil
        btGraceNotified = false
        NotificationManager.shared.clearGraceNotification()
        // Sensory zostają aktywne — dashboard ma dalej pokazywać żywe wskaźniki.
    }

    // MARK: — TCP akcja

    func toggleTCP() {
        if session.tcpState.isConnected {
            session.disconnect()
        } else {
            // 1. Powiedz motocyklowi przez BT że jesteśmy połączeni z WiFi
            bt.sendPhoneTCPConnected()
            // 2. Poczekaj chwilę żeby motocykl przetworzył BT wiadomość
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                guard let port = UInt16(self.tcpPort) else { return }
                self.session.connect(host: self.tcpHost, port: port)
            }
        }
    }

}
