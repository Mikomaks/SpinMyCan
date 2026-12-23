// DebugScreens.swift
// Screens filled with made-up rides, for looking at them in the simulator without touching
// the real library:  SIMCTL_CHILD_LIB_UI=rides|stats|map|poster|corners|compare

#if DEBUG
import SwiftUI
import CoreLocation

extension FrameRenderer {
    /// DASH_SHOT=1 → Documents/dash: themes, own layouts, ghost, warnings.
    static func debugWriteDashShots() {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("dash")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func save(_ name: String, _ screen: DashboardScreen = .classic, dark: Bool = true, font: DashFont = .rounded, _ set: (FrameRenderer) -> Void) {
            let r = FrameRenderer.sample(screen); r.isDarkMode = dark; r.dashFont = font; set(r)
            try? r.renderImage(scale: 1).pngData()?.write(to: dir.appendingPathComponent("\(name).png"))
        }
        for t in DashTheme.allCases { for d in [true, false] { save("theme_\(t.rawValue)_\(d ? "dark" : "light")", dark: d) { $0.theme = t } } }
        save("custom", .custom) { _ in }
        save("custom_tiles", .custom) { r in
            r.theme = .blue
            r.customLayout = CustomLayout(tiles: [DashTile(.speed, 0, 0, .init(1, 1)), DashTile(.gear, 1, 0), DashTile(.rpm, 2, 0, .init(2, 1)), DashTile(.tyres, 0, 1),
                DashTile(.compass, 1, 1), DashTile(.mode, 2, 1), DashTile(.maxLean, 3, 1), DashTile(.odo, 0, 2), DashTile(.clock, 1, 2), DashTile(.music, 2, 2, .init(2, 1))])
        }
        save("custom_pixel", .custom, dark: false, font: .pixel) { r in
            r.customLayout = CustomLayout(header: false, tiles: [DashTile(.lean, 0, 0), DashTile(.speed, 1, 0, .init(2, 3)), DashTile(.throttle, 3, 0, .init(1, 1)), DashTile(.lean, 3, 1, .init(1, 1)), DashTile(.trip, 3, 2)])
        }
        save("ghost") { $0.ghost = GhostSnapshot(name: "Przełęcz Krowiarki", delta: -1.4, progress: 0.62, ghost: 0.57, gapM: -80, predicted: 142.3, best: 143.7) }
        save("ghost_lean", .lean) { $0.ghost = GhostSnapshot(name: "Przełęcz", delta: 2.8, progress: 0.31, ghost: 0.38, gapM: 120, predicted: 146.5, best: 143.7) }
        var a = DashAlerts()
        let hot = a.update(.init(coolantC: 118))[0]
        save("alert") { $0.overlay = .init(banner: .init(notification: hot, messages: [hot.message], more: 0, slide: 1, expand: 0)) }
        save("fall") { $0.overlay = .init(banner: .init(notification: DashNotification(uid: 1, category: 205, appId: "fall", appName: "SpinMyCan", title: String(localized: "Wywrotka? Naciśnij OK, jeśli nic Ci nie jest"), canAccept: true), messages: [], more: 0, slide: 1, expand: 0)) }
        try? Data().write(to: dir.appendingPathComponent("done"))
    }
}

struct DebugLibraryRoot: View {
    let mode: String
    @State private var ready: (SessionStorage, RideDigestStore, [SessionSummary])?

    var body: some View {
        Group {
            if let (storage, digests, season) = ready {
                switch mode {
                case "poster":
                    YearPosterView(stats: .compute(storage.library, digests: digests.digests, year: 2026), lines: digests.digests.values.map(\.lines))
                case "corners":
                    let r = season[11]
                    NavigationStack { CornersView(ride: r, corners: Corner.find(r.points)) }
                case "compare":
                    CompareRidesView(pair: RidePair(a: season[2], b: season[14], nameA: digests.title(SessionMeta(from: season[2])), nameB: digests.title(SessionMeta(from: season[14]))))
                default:
                    RideLibraryView(storage: storage, digests: digests, onPlay: { _ in }, startTab: .init(rawValue: mode) ?? .rides)
                }
            } else { ProgressView() }
        }
        .task {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("demo-library")
            try? FileManager.default.removeItem(at: folder)
            let season = FeatureSelfTest.demoSeason()
            let storage = SessionStorage(folder: folder)
            for s in season { try? storage.save(s) }
            let digests = RideDigestStore(folder: folder)
            digests.debugSet(Dictionary(uniqueKeysWithValues: season.map { s in
                var d = RideDigest(s)
                let far = d.keyPoints.count == 3 ? d.keyPoints[1] : .init()
                let town = far.latitude < 49.45 ? "Zakopane" : far.latitude < 49.85 ? (far.longitude > 20.1 ? "Dobczyce" : "Myślenice") : far.longitude < 19.7 ? "Alwernia" : far.longitude > 20.2 ? "Niepołomice" : "Mogilany"
                let last = d.lines.last?.last.map { RoutePlan.metres($0, d.keyPoints[0]) < 3000 } ?? true
                d.places = [d.keyPoints[0].latitude < 49.6 ? "Zakopane" : "Kraków", town, last ? "Kraków" : town]
                return (s.id, d)
            }))
            try? await Task.sleep(for: .milliseconds(300))
            ready = (storage, digests, season)
        }
    }
}
#endif
