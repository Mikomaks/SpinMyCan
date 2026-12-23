// DebugScreens.swift
// Screens filled with made-up rides, for looking at them in the simulator without touching
// the real library:  SIMCTL_CHILD_LIB_UI=rides|stats|map|poster|corners|compare

#if DEBUG
import SwiftUI
import CoreLocation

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
