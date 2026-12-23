// ContentView+Rides.swift
// Recording, segments and the ride library.
// (State lives in ContentView.swift; these are its extensions, split by area.)

import SwiftUI

extension ContentView {

    // MARK: — Recorder Card

    var recorderCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(String(localized: "Trasa"), icon: "record.circle") {
                if recorder.isRecording {
                    HStack(spacing: 6) {
                        Circle().fill(Color.red).frame(width: 8, height: 8)
                        Text(motionFmtTime(recorder.recordingSec))
                            .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                            .foregroundColor(.red)
                    }
                } else if autoRecord {
                    Text("auto")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(AppStyle.inset, in: Capsule())
                }
            }

            if recorder.isRecording {
                HStack(spacing: 0) {
                    StatTile(label: "KM", value: String(format: "%.1f", recorder.currentDistKm))
                    StatTile(label: "MAX KM/H", value: "\(Int(recorder.maxSpeedKmh))")
                    StatTile(label: "MAX L", value: String(format: "%.0f°", recorder.maxLeanLeft), color: .blue)
                    StatTile(label: String(localized: "MAX P"), value: String(format: "%.0f°", recorder.maxLeanRight), color: .red)
                }
                .padding(.vertical, 10)
                .background(AppStyle.inset, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Button {
                if recorder.isRecording {
                    // Stop → pokaż podsumowanie
                    if let summary = recorder.stop() {
                        sessionSummary = summary
                    }
                } else {
                    recorder.start()
                }
            } label: {
                Label(recorder.isRecording ? String(localized: "Zatrzymaj i podsumuj") : String(localized: "Nagraj trasę"),
                      systemImage: recorder.isRecording ? "stop.fill" : "record.circle")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(recorder.isRecording ? Color(.label) : AppStyle.accent)
            .foregroundStyle(recorder.isRecording ? Color(.systemBackground) : .white)

            // ── Tryb pasażera — pełny ekran telefonu jako licznik przechyłu ──
            Button {
                showRiderMode = true
            } label: {
                LinkRow(title: String(localized: "Licznik przechyłu na cały ekran"), icon: "iphone.gen3.radiowaves.left.and.right", tint: .orange)
            }
            .buttonStyle(.plain)

            if !recorder.isRecording {
                Text(autoRecord
                     ? String(localized: "Trasa zacznie się nagrywać sama po połączeniu z motocyklem.")
                     : String(localized: "Auto-nagrywanie jest wyłączone — trasę startujesz ręcznie."))
                    .font(.caption2).foregroundColor(.secondary)
            }
        }
        .card()
    }

    var segmentsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardHeader(String(localized: "Odcinki"), icon: "flag.checkered")
                Spacer()
                Text("\(segments.segments.count)")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(AppStyle.inset)
                    .cornerRadius(6)
            }

            SegmentRecorderControl(manager: segments) { if !motion.isActive { motion.start() } }

            if !segments.liveText.isEmpty, !segments.isRecording {
                Text(segments.liveText)
                    .font(.system(.footnote, design: .monospaced).weight(.semibold))
                    .foregroundColor(.green)
            }

            Button {
                showSegments = true
            } label: {
                LinkRow(title: String(localized: "Wszystkie odcinki i przejazdy"), icon: "list.bullet")
            }
            .buttonStyle(.plain)
        }
        .card()
    }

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

    // MARK: — Library Card (zapisane sesje)

    var libraryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CardHeader(String(localized: "Biblioteka tras"), icon: "books.vertical", tint: .purple)
                Spacer()
                Text("\(storage.library.count)")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(AppStyle.inset)
                    .cornerRadius(6)
            }

            if storage.library.isEmpty {
                Text("Brak nagranych tras. Każda nagrana trasa pojawi się tutaj.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.vertical, 8)
            } else {
                // Pokaż 2 najnowsze sesje + przycisk zobacz wszystkie
                ForEach(storage.library.prefix(2)) { meta in
                    Button {
                        if let s = storage.load(id: meta.id) {
                            replay.load(s)
                            replay.play()
                            showPlayer = true
                        }
                    } label: {
                        HStack(spacing: 10) {
                            RouteThumb(lines: rideDigests.digests[meta.id]?.lines ?? []).frame(width: 46, height: 46)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rideDigests.title(meta))
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.primary).lineLimit(1)
                                Text(libRowTitle(meta)).font(.caption2).foregroundColor(.secondary)
                                Text(libRowSubtitle(meta))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        .padding(10)
                        .background(AppStyle.inset, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                showLibrary = true
            } label: {
                LinkRow(title: String(localized: "Wszystkie zapisane trasy"), icon: "list.bullet", tint: .purple)
            }
            .buttonStyle(.plain)
        }
        .card()
    }

    func libRowTitle(_ m: SessionMeta) -> String {
        let f = DateFormatter(); f.dateFormat = "dd.MM HH:mm"
        return "\(f.string(from: m.startTime)) · \(motionFmtTime(m.durationSec))"
    }

    func libRowSubtitle(_ m: SessionMeta) -> String {
        String(format: "%.1f km · max %d km/h · L%.0f° R%.0f°",
               m.totalDistKm, Int(m.maxSpeedKmh), m.maxLeanLeft, m.maxLeanRight)
    }

}
