// ContentView+Rides.swift
// Chips of the dash info strip.
// (State lives in ContentView.swift; these are its extensions, split by area.)

import SwiftUI

extension ContentView {

    /// Pigułki paska informacyjnego deski, w kolejności ważności: odcinek, potem
    /// pogoda. Statyczna, bo woła ją też dostawca klatek z wątku tła — stąd
    /// odczyt przez migawki pod blokadą, a nie wprost z @Published.
    static func dashChips(segments: SegmentManager?, weather: WeatherManager?,
                          navRemaining: Double, headingDeg: Double) -> [DashChip] {
        var out: [DashChip] = []
        if let c = segments?.chipSnapshot() { out.append(c) }
        if let a = weather?.aheadSnapshot() {
            out += a.chips(now: Date(), navRemaining: navRemaining, headingDeg: headingDeg)
        }
        return out
    }
}
