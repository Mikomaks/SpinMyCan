// ContentView+Debug.swift
// Environment switches for the simulator: screenshots, demo data, self-tests (DEBUG builds only).
//   SIMCTL_CHILD_<NAME>=1 xcrun simctl launch booted com.mikomaks.spinmycan

#if DEBUG
import SwiftUI
import UIKit
import CoreLocation
import MapKit
import WebKit

extension ContentView {

    func runDebugHooks() {
        if ProcessInfo.processInfo.environment["DISCO_SHOT"] != nil {
            let forceLight = ProcessInfo.processInfo.environment["DISCO_LIGHT"] != nil
            FrameRenderer.debugWriteDiscoShot(dark: forceLight ? false : isDark)
        }
        if ProcessInfo.processInfo.environment["CLASSIC_SHOT"] != nil {
            FrameRenderer.debugWriteClassicShot(dark: isDark)
        }
        if ProcessInfo.processInfo.environment["BLOCK_SHOT"] != nil {
            FrameRenderer.debugWriteBlockShots()
        }
        if ProcessInfo.processInfo.environment["README_SHOTS"] != nil {
            FrameRenderer.debugWriteReadmeMedia()
        }
        if let dest = ProcessInfo.processInfo.environment["NAV_GO"] {
            // NAV_GO=50.035,19.84 — sets off there at once (drive with: simctl location … start).
            setActiveScreen(DashboardScreen.navClassic.rawValue)
            navManager.navigateToSharedLink("https://maps.apple.com/?ll=\(dest)", name: "Test", from: nil)
        }
        if ProcessInfo.processInfo.environment["PLAN_UI"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                openPlanner([NavStop(name: "Zakopane", coord: .init(latitude: 49.2992, longitude: 19.9496)),
                             NavStop(name: "Szczawnica", coord: .init(latitude: 49.4237, longitude: 20.4869))])
            }
        }
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["HOME_DEMO"] != nil { debugSeedHome() }
        #endif
        if ProcessInfo.processInfo.environment["DASH_SHOT"] != nil { FrameRenderer.debugWriteDashShots() }
        if ProcessInfo.processInfo.environment["EDITOR_UI"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { showLayoutEditor = true } }
        if ProcessInfo.processInfo.environment["FALL_UI"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { fallAlarm.begin() } }
        if ProcessInfo.processInfo.environment["NAV_SHOT"] != nil {
            FrameRenderer.debugWriteNavShots()
        }
        if ProcessInfo.processInfo.environment["FEATURE_TEST"] != nil {
            FeatureSelfTest.run()
        }
        if let path = ProcessInfo.processInfo.environment["VIDEO_IMPORT"],
           let copy = try? PickedMovie.copyToTemp(URL(fileURLWithPath: path)) {
            // Przeróbka filmu jak z Galerii (test w symulatorze).
            videoProvider.importVideo(from: copy, title: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
        }
        if ProcessInfo.processInfo.environment["BUS_UI"] != nil {
            bikeLink.debugSeedBus()
            // Podgląd magistrali otwiera się z ustawień, więc najpierw one.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { openSettings(at: "can") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { showBusViewer = true }
        }
        if let anchor = ProcessInfo.processInfo.environment["SETTINGS_UI"] {
            if ProcessInfo.processInfo.environment["UI_DEMO"] != nil { bikeLink.debugSeedBus() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { openSettings(at: anchor.isEmpty ? nil : anchor) }
        }
        if ProcessInfo.processInfo.environment["UI_DEMO"] != nil {
            // Dane pokazowe do zrzutów ekranu głównego w symulatorze.
            bikeLink.debugSeedBus()
            motion.maxLeanLeft = 38; motion.maxLeanRight = 41; motion.maxSpeedKmh = 164
            if segments.segments.isEmpty { FeatureSelfTest.seed(segments) }
        }
        if ProcessInfo.processInfo.environment["SEGMENTS_UI"] != nil {
            if segments.segments.isEmpty { FeatureSelfTest.seed(segments) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { showSegments = true }
        }
        if ProcessInfo.processInfo.environment["RIDER_MODE"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                showRiderMode = true
                // Symulator nie ma IMU — wstrzykujemy rekordy, żeby dało się
                // sprawdzić kropki MAX na łuku.
                if ProcessInfo.processInfo.environment["RIDER_FAKE"] != nil {
                    motion.maxLeanLeft = 38
                    motion.maxLeanRight = 47
                    motion.maxSpeedKmh = 164
                }
            }
        }
        if ProcessInfo.processInfo.environment["SHARE_UI"] != nil {
            // Konfigurator plakatu na trasie pokazowej.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { SessionShareHelper.shareScreenshot(FeatureSelfTest.demoRide()) }
        }
        if ProcessInfo.processInfo.environment["RIDE_UI"] != nil {
            // Widok trasy jak po „Zakończ trasę” (trasa pokazowa z silnikiem i piosenkami).
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { sessionSummary = FeatureSelfTest.demoRide() }
        }
        if ProcessInfo.processInfo.environment["SHARE_SHOT"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                // Bez tras w bibliotece (czysty symulator) — trasa pokazowa z silnikiem i piosenkami.
                let s = storage.library.first.flatMap { storage.load(id: $0.id) } ?? FeatureSelfTest.demoRide()
                SessionShareHelper.debugRenderShare(s, name: "share_1day.png", options: ShareOptions())
                var all = ShareOptions()
                all.songsOnMap = true; all.songList = true
                SessionShareHelper.debugRenderShare(s, name: "share_full.png", options: all)
                all.gearsPie = true
                SessionShareHelper.debugRenderShare(s, name: "share_pie.png", options: all)
                all.gearsPie = false
                all.format = .post
                SessionShareHelper.debugRenderShare(s, name: "share_post.png", options: all)
                // Wariant wielodniowy — test zakresu dat (trasa 14→16 sierpnia)
                var multi = s
                let cal = Calendar.current
                if let newEnd = cal.date(byAdding: .day, value: 2, to: s.endTime) {
                    multi = SessionSummary(
                        id: UUID(), startTime: s.startTime, endTime: newEnd,
                        totalDistKm: s.totalDistKm, maxSpeedKmh: s.maxSpeedKmh,
                        avgSpeedKmh: s.avgSpeedKmh, maxLeanLeft: s.maxLeanLeft,
                        maxLeanRight: s.maxLeanRight, maxGforce: s.maxGforce, points: s.points)
                    SessionShareHelper.debugRenderShare(multi, name: "share_3day.png")
                }
            }
        }
        if ProcessInfo.processInfo.environment["MEM_SHOT"] != nil {
            memories.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                let ms = memories.snapshot()
                renderer.activeScreen = DashboardScreen.memories.rawValue
                // Fallback mock (biblioteka symulatora bywa pusta) — weryfikacja mozaiki:
                // 2 pionowe + 1 poziome = najgorszy przypadek pakowania szerokości.
                func mock(_ w: Int, _ h: Int, _ c1: UIColor, _ c2: UIColor, _ label: String) -> UIImage {
                    UIGraphicsImageRenderer(size: CGSize(width: w, height: h)).image { c in
                        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                            colors: [c1.cgColor, c2.cgColor] as CFArray, locations: [0,1])!
                        c.cgContext.drawLinearGradient(g, start: .zero,
                            end: CGPoint(x: w, y: h), options: [])
                        (label as NSString).draw(at: CGPoint(x: 20, y: 20),
                            withAttributes: [.font: UIFont.boldSystemFont(ofSize: CGFloat(h)/6),
                                             .foregroundColor: UIColor.white])
                    }
                }
                let mocks = [
                    mock(1200, 1600, .systemIndigo, .systemPink,   "PION 3:4"),
                    mock(1600,  900, .systemTeal,   .systemOrange, "POZIOM 16:9"),
                    mock(1200, 1600, .systemGreen,  .systemYellow, "PION 3:4"),
                ]
                renderer.memCurrent = ms.current.isEmpty ? mocks : ms.current
                renderer.memPrevious = ms.previous
                renderer.memSwitchAt = ms.switchAt - 2
                renderer.memCaption = ms.caption.isEmpty ? "14 sierpnia 2023" : ms.caption
                renderer.memStatus = ms.status
                let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("mem.png")
                try? renderer.renderImage().pngData()?.write(to: url)
                NSLog("[MEM_SHOT] zapisano — realneZdjęcia=\(ms.current.count) status=\(ms.status)")
            }
        }
    }

    #if targetEnvironment(simulator)
    /// HOME_DEMO=1: a made-up season and mileage, only where there is nothing yet.
    /// HOME_DEMO=wifi|ride: also the step of the big button.
    func debugSeedHome() {
        if storage.library.isEmpty { for s in FeatureSelfTest.demoSeason().suffix(12) { try? storage.save(s) } }
        if Odometer().km == nil { Odometer().note(12_480) }
        let mode = ProcessInfo.processInfo.environment["HOME_DEMO"]
        if mode == "wifi" { wifiSSID = "MOTO-1234"; wifiPassword = "demo" }
        if mode == "ride" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { startRide() } }
    }
    #endif
}
#endif
