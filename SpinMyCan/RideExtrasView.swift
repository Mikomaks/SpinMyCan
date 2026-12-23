// RideExtrasView.swift
// Ride summary: the player sheet and the statistics under it.

import SwiftUI
import MapKit

/// Trasa po „Zakończ trasę” (i po odzyskaniu przerwanej) — ten sam widok co trasa
/// otwarta z biblioteki: mapa z odtwarzaniem, wykresy, statystyki, eksport.
struct RideSheet: View {
    @StateObject private var replay: ReplayManager

    init(summary: SessionSummary) {
        _replay = StateObject(wrappedValue: { let r = ReplayManager(); r.load(summary); return r }())
    }

    var body: some View { SessionPlayerView(replay: replay) }
}

/// Część widoku trasy pod wykresami: czas, przeciążenie, silnik, piosenki, usuwanie.
struct RideExtrasView: View {
    let summary: SessionSummary
    var seek: (TimeInterval) -> Void
    var onDeleted: () -> Void
    @State private var routeDeleted = false

    private func fmtTime(_ s: Int) -> String {
        let h = s/3600, m = (s%3600)/60, ss = s%60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, ss)
                     : String(format: "%02d:%02d", m, ss)
    }

    var body: some View {
        VStack(spacing: 16) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                SummaryStatBox(label: String(localized: "W RUCHU"), value: fmtTime(summary.movingSec),
                               icon: "timer", color: .green)
                SummaryStatBox(label: String(localized: "ŁĄCZNIE"), value: fmtTime(summary.durationSec),
                               icon: "clock", color: .secondary)
                SummaryStatBox(label: "MAX G-FORCE", value: String(format: "%.2f g", summary.maxGforce),
                               icon: "arrow.up.circle", color: .orange)
                SummaryStatBox(label: String(localized: "PUNKTÓW GPS"), value: "\(summary.points.count)",
                               icon: "mappin.and.ellipse", color: .blue)
            }
            .padding(.horizontal)

            // ── Silnik (tylko trasy nagrane z mostkiem CAN) ──
            if let eng = summary.engineStats {
                VStack(alignment: .leading, spacing: 8) {
                    CardHeader(String(localized: "Silnik"), icon: "engine.combustion")
                        .padding(.horizontal)

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        SummaryStatBox(label: String(localized: "MAX OBROTY"), value: "\(eng.maxRPM)",
                                       icon: "gauge.high", color: .red)
                        SummaryStatBox(label: String(localized: "ŚRED. OBROTY W RUCHU"), value: "\(eng.avgRPM)",
                                       icon: "gauge.medium", color: .orange)
                    }
                    .padding(.horizontal)

                    // Czas na biegach: sześć słupków, wysokość = udział czasu
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(0..<6, id: \.self) { i in
                            VStack(spacing: 3) {
                                Text(String(format: "%.0f%%", eng.gearShare[i] * 100))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundColor(.secondary)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(Color.red.opacity(0.75))
                                    .frame(height: max(2, 60 * eng.gearShare[i]))
                                Text("\(i + 1)")
                                    .font(.system(.caption, design: .monospaced).weight(.bold))
                                Text(fmtTime(Int(eng.gearSeconds[i + 1].rounded())))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 110, alignment: .bottom)
                    .padding(.horizontal)

                    Text(String(localized: "Zmian biegów: \(eng.shifts)")
                         + (eng.coverage < 0.95 ? String(format: String(localized: " · dane z silnika dla %.0f%% trasy"), eng.coverage * 100) : ""))
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                }
            }


            // ── Piosenki (od v1.18.0) — dotknięcie przewija odtwarzanie do tej chwili ──
            if let tracks = summary.tracks, !tracks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    CardHeader(String(localized: "Muzyka"), icon: "music.note", tint: .green)
                        .padding(.horizontal)
                    ForEach(Array(tracks.enumerated()), id: \.offset) { i, t in
                        let at = t.time.timeIntervalSince(summary.startTime)
                        Button { seek(at) } label: {
                            HStack(spacing: 10) {
                                Text(fmtTime(max(0, Int(at))))
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .frame(width: 58, alignment: .leading)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                    Text(t.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if t == summary.favoriteTrack {
                                    Image(systemName: "star.fill").foregroundColor(.yellow).font(.caption)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)
                    }
                }
            }

            // ── Usuń trasę (przytrzymaj — celowo, żeby nie skasować przypadkiem) ──
            Label(routeDeleted ? String(localized: "Trasa usunięta ✓") : String(localized: "Przytrzymaj, aby usunąć trasę"),
                  systemImage: routeDeleted ? "checkmark.circle" : "trash")
                .font(.caption.bold())
                .foregroundColor(routeDeleted ? .secondary : .red)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background((routeDeleted ? Color.gray : Color.red).opacity(0.12))
                .cornerRadius(10)
                .padding(.horizontal)
                .onLongPressGesture(minimumDuration: 0.8) {
                    guard !routeDeleted else { return }
                    SessionStorage.shared.delete(id: summary.id)
                    routeDeleted = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { onDeleted() }
                }
        }
    }
}

// MARK: — Kafelek statystyki

private struct SummaryStatBox: View {
    let label: String
    let value: String
    let icon:  String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .foregroundColor(color)
                    .font(.caption)
                Text(label)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.secondary)
                    .tracking(0.5)
            }
            Text(value)
                .font(.system(size: 28, weight: .black, design: .rounded))
                .foregroundColor(.primary)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.08))
        .cornerRadius(12)
    }
}
