// TachoLogo.swift
// The app's logo, drawn: main screen, home-screen widget, Dynamic Island.
// The same file is in SpinMyCan/ and in ride_widget/ (tools/imports_check.py compares them).

import SwiftUI

/// Colours of the app icon (tools/generate_icon.swift).
enum Tacho {
    static let green  = Color(red: 0.18, green: 0.82, blue: 0.38)
    static let yellow = Color(red: 1.00, green: 0.76, blue: 0.00)
    static let red    = Color(red: 0.94, green: 0.18, blue: 0.18)
    static let needle = Color(red: 1.00, green: 0.42, blue: 0.00)
    static let hub    = Color(red: 0.80, green: 0.80, blue: 0.84)
    static let bg     = Color(red: 0.08, green: 0.08, blue: 0.10)
    static let maxRpm = 11_000.0
}

/// The app's logo: the tachometer from the icon. The needle shows the RPM from the CAN bus,
/// without it it stands where it does on the icon.
struct TachoLogo: View {
    var rpm: Int?

    private var fraction: Double {
        guard let rpm else { return 0.72 }
        return min(1, max(0, Double(rpm) / Tacho.maxRpm))
    }

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let lw = max(1.5, s * 0.12)
            ZStack {
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(AngularGradient(colors: [Tacho.green, Tacho.green, Tacho.yellow, Tacho.red],
                                            center: .center, startAngle: .degrees(0), endAngle: .degrees(270)),
                            style: StrokeStyle(lineWidth: lw, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .padding(lw / 2)
                Capsule()
                    .fill(Tacho.needle)
                    .frame(width: max(1.5, s * 0.09), height: s * 0.40)
                    .offset(y: -s * 0.18)
                    .rotationEffect(.degrees(-135 + 270 * fraction))
                Circle()
                    .fill(Tacho.hub)
                    .frame(width: s * 0.2, height: s * 0.2)
            }
            .frame(width: s, height: s)
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
