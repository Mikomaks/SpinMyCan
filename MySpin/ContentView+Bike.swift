// ContentView+Bike.swift
// CAN board card: live values, trouble codes, notifications, firmware update.
// (State lives in ContentView.swift; these are its extensions, split by area.)

import SwiftUI
import UIKit

extension ContentView {

    // MARK: — Segments Card (ulubione odcinki)

    /// Znaczek źródła przechyłu w nagłówku deski; nil = mostek wyłączony, znaczka nie ma.
    static func leanSource(enabled: Bool, fromBike: Bool, simulated: Bool) -> LeanSource? {
        guard enabled else { return nil }
        guard fromBike else { return .phone }
        return simulated ? .simulated : .bike
    }

    var bikeLinkCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                CardHeader(String(localized: "Mostek CAN"), icon: "cable.connector")
                Spacer()
                Toggle("", isOn: $bikeLinkOn)
                    .labelsHidden()
                    .tint(AppStyle.accent)
            }
            .onChange(of: bikeLinkOn) { _, on in
                if on { bikeLink.start() } else { bikeLink.stop() }
            }

            if bikeLinkOn {
                HStack(spacing: 8) {
                    Circle()
                        .fill(bikeLink.state == .connected ? Color.green
                              : (bikeLink.state == .searching || bikeLink.state == .connecting ? .orange : .red))
                        .frame(width: 8, height: 8)
                    Text(bikeLink.state.label)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                if let t = bikeLink.live {
                    HStack {
                        bikeStat(t.engineFresh ? "\(t.rpm)" : "—", String(localized: "OBR/MIN"))
                        bikeStat(t.engineFresh ? (t.gear == 0 ? "N" : "\(t.gear)") : "—", String(localized: "BIEG"))
                        bikeStat(t.engineFresh ? "\(t.throttleRaw)" : "—", String(localized: "GAZ (SUR.)"))
                        bikeStat(t.leanFresh ? String(format: "%.1f°", abs(t.leanDeg)) : "—",
                                 t.leanFresh ? (t.leanDeg < -0.5 ? String(localized: "PRZECHYŁ L") : (t.leanDeg > 0.5 ? String(localized: "PRZECHYŁ P") : String(localized: "PRZECHYŁ"))) : String(localized: "PRZECHYŁ"))
                    }
                    if t.ext {
                        HStack {
                            bikeStat(t.coolantC.map { String(format: "%.0f°C", $0) } ?? "—", String(localized: "PŁYN"))
                            bikeStat(t.airC.map { String(format: "%.0f°C", $0) } ?? "—", String(localized: "POWIETRZE"))
                            bikeStat(t.rideMode ?? "—", String(localized: "TRYB"))
                            bikeStat(t.traction.map { $0 == 0 ? "OFF" : "\($0)" } ?? "—", String(localized: "TRAKCJA"))
                        }
                    }
                    Text((t.busFps > 0 ? String(localized: "\(t.busFps) ramek/s na magistrali")
                                       : String(localized: "Płytka połączona, magistrala milczy (zapłon wyłączony albo nie wpięta)"))
                         + (t.fwVersion > 0 ? String(localized: " · program płytki v\(t.fwVersion)") : ""))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    // Jakość łącza Bluetooth: przy dużych stratach wskazania na desce się spóźniają.
                    if bikeLink.quality.rate > 0 {
                        let ql = bikeLink.quality
                        let bad = ql.lost * 10 > ql.rate || ql.maxGapMs > 150
                        Text(String(localized: "Łącze: \(ql.rate) pakietów/s")
                             + (ql.lost > 0 ? String(localized: ", zgubione \(ql.lost)") : "")
                             + String(localized: ", najdłuższa przerwa \(ql.maxGapMs) ms")
                             + (t.connIntervalMs.map { String(format: String(localized: ", odstęp Bluetooth %.0f ms"), $0) } ?? ""))
                            .font(.caption2)
                            .foregroundColor(bad ? .orange : .secondary)
                    }
                    if t.simulated {
                        Label("Płytka nadaje dane testowe — nie wpinaj jej tak w motocykl.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.caption2.bold())
                            .foregroundColor(.orange)
                    }
                }

                firmwareUpdateRow
                if bikeLink.diagSupported { diagnosticsRow }
                notificationsRow

                Toggle(isOn: $bikeLeanOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Przechył z czujnika motocykla").font(.subheadline)
                        Text(motion.leanFromBike ? String(localized: "Teraz: czujnik motocykla")
                                                 : String(localized: "Teraz: telefon (przejmuje sam, gdy płytka milczy)"))
                            .font(.caption2).foregroundColor(.secondary)
                    }
                }
                .tint(.red)
                .onChange(of: bikeLeanOn) { _, on in bikeLink.setUseBikeLean(on) }

                Toggle(isOn: $bikeSpeedOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Prędkość z przedniego koła").font(.subheadline)
                        Text(bikeLink.wheelFactor.map {
                                String(format: String(localized: "Przelicznik potwierdzony GPS-em (%.2f%% względem założenia). Reaguje od razu, działa w tunelu."),
                                       ($0 / WheelSpeedCalibration.expected - 1) * 100)
                             } ?? String(localized: "Czeka na potwierdzenie z GPS: ok. pół minuty równej jazdy powyżej 30 km/h. Do tego czasu deska pokazuje GPS."))
                            .font(.caption2).foregroundColor(.secondary)
                    }
                }
                .tint(.red)
                .onChange(of: bikeSpeedOn) { _, on in bikeLink.setUseWheelSpeed(on) }

                Toggle(isOn: $canRawLog) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Zapis ramek do rozszyfrowania").font(.subheadline)
                        Text(String(format: String(localized: "Wszystkie ramki + GPS i przechył telefonu, ok. 50 MB na godzinę jazdy. Logi starsze niż 14 dni znikają same. Zajęte: %.0f MB z %.0f."),
                                    Double(bikeLink.logTotalBytes) / 1_048_576,
                                    Double(BikeLinkManager.logQuotaBytes) / 1_048_576))
                            .font(.caption2).foregroundColor(.secondary)
                    }
                }
                .tint(.red)
                .onChange(of: canRawLog) { _, on in bikeLink.setLogging(on) }

                if canRawLog, !bikeLink.logName.isEmpty {
                    Text(String(format: "%@ · %.1f MB · %d ID%@", bikeLink.logName,
                                Double(bikeLink.logBytes) / 1_048_576, bikeLink.logIDs,
                                bikeLink.logLost > 0 ? String(localized: " · zgubione pakiety: \(bikeLink.logLost)") : ""))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                Button {
                    showBusViewer = true
                } label: {
                    LinkRow(title: String(localized: "Podgląd magistrali na żywo"), icon: "waveform.path.ecg")
                }
                .buttonStyle(.plain)

                HStack(spacing: 10) {
                    Button {
                        let files = BikeLinkManager.logFiles()
                        guard !files.isEmpty else { return }
                        let av = UIActivityViewController(activityItems: files, applicationActivities: nil)
                        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
                           let root  = scene.windows.first?.rootViewController {
                            var vc = root
                            while let pres = vc.presentedViewController { vc = pres }
                            vc.present(av, animated: true)
                        }
                    } label: {
                        Label("Wyślij logi", systemImage: "square.and.arrow.up")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)

                    Button("Zapomnij płytkę") { bikeLink.forget() }
                        .font(.caption)
                        .buttonStyle(.bordered)
                }
            }
        }
        .card()
    }

    /// Trouble codes through the board (docs/DIAGNOSTICS.md). Reading only listens to the bus;
    /// clearing asks for confirmation, then reads the list again and says what really happened.
    var diagnosticsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("KODY BŁĘDÓW (FI)").font(.caption2.bold()).foregroundColor(.secondary)
            HStack(spacing: 8) {
                Button {
                    bikeLink.readStoredCodes()
                } label: {
                    Label("Odczytaj", systemImage: "magnifyingglass").font(.subheadline.bold())
                }
                .buttonStyle(.bordered)
                Button(role: .destructive) {
                    showClearCodes = true
                } label: {
                    Label("Skasuj kody", systemImage: "trash").font(.subheadline.bold())
                }
                .buttonStyle(.bordered)
                Spacer()
                Button("Test OBD") { bikeLink.probeObd() }
                    .font(.caption)
            }
            .disabled(diagBusy)
            .confirmationDialog("Skasować kody błędów i lampkę FI?", isPresented: $showClearCodes, titleVisibility: .visible) {
                Button("Skasuj kody", role: .destructive) { bikeLink.clearCodes() }
                Button("Anuluj", role: .cancel) {}
            } message: {
                Text("Zapłon włączony, silnik ZGASZONY, motocykl stoi. Płytka na kilka sekund zacznie nadawać na szynę, potem wraca do samego nasłuchu. Jeśli usterka nadal jest, kod i lampka wrócą.")
            }
            switch bikeLink.diagState {
            case .idle:
                Text("Odczyt tylko słucha szyny — działa zawsze, gdy zapłon jest włączony. Kasowanie: zapłon włączony, silnik zgaszony; trwa do pół minuty i samo sprawdza wynik.")
                    .font(.caption2).foregroundColor(.secondary)
            case .running(let step):
                HStack(spacing: 6) {
                    ProgressView()
                    Text(diagStepText(step)).font(.caption)
                }
            case .finished(let report):
                diagReportView(report)
            case .failed(let msg):
                VStack(alignment: .leading, spacing: 4) {
                    Text(msg).font(.caption).foregroundColor(.orange)
                    Button("OK") { bikeLink.clearDiagnosticResult() }.font(.caption)
                }
            }
        }
        .padding(.top, 4)
    }

    func diagStepText(_ step: DiagStep) -> String {
        switch step {
        case .listening:       return String(localized: "Czytam listę kodów z szyny…")
        case .clearing(let n): return String(localized: "Kasuję kody… (próba \(n) z 3)")
        case .verifying:       return String(localized: "Sprawdzam, czy kody zniknęły…")
        case .probing:         return String(localized: "Pytam sterowniki…")
        }
    }

    @ViewBuilder
    func diagReportView(_ r: DiagReport) -> some View {
        let verdict = Obd.verdict(r)
        VStack(alignment: .leading, spacing: 4) {
            Text(verdict.text).font(.caption.bold()).foregroundColor(verdict.ok ? .green : .orange)
            // The list that is in the bike now: after clearing — the one read afterwards.
            let list = r.kind == .clear ? r.after : r.before
            if let list, !list.codes.isEmpty {
                ForEach(list.codes, id: \.self) { code in
                    Text(Obd.describe(code)).font(.caption.monospaced())
                }
            }
            if r.kind == .clear, let before = r.before, before.total > 0 {
                Text("Przed kasowaniem: \(before.codes.joined(separator: ", "))")
                    .font(.caption2).foregroundColor(.secondary)
            }
            if r.kind == .probe {
                ForEach(r.replies.indices, id: \.self) { i in
                    let reply = r.replies[i]
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Obd.ecuName(reply.ecu, ext: reply.ext)).font(.caption.bold())
                        Text(Obd.summary(.probe, reply)).font(.caption.monospaced())
                    }
                }
                Text("Odpowiedź OBD dotyczy tylko kodów emisyjnych — pełną listę pokazuje „Odczytaj”.")
                    .font(.caption2).foregroundColor(.secondary)
            }
            if r.kind != .read {
                Text("Ramek dostarczonych \(r.tx.sent), powtórzeń po kolizji \(r.tx.failed), licznik błędów nadawania \(r.tx.errorCounter)")
                    .font(.caption2).foregroundColor(r.tx.sent == 0 ? .orange : .secondary)
            }
            Button("OK") { bikeLink.clearDiagnosticResult() }.font(.caption)
        }
    }

    /// Phone notifications on the dash (docs/NOTIFICATIONS.md): the switch, its state and a
    /// test notification that needs neither the board nor a message from anyone.
    var notificationsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("POWIADOMIENIA NA DESCE").font(.caption2.bold()).foregroundColor(.secondary)
            Toggle(isOn: $notifEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Powiadomienia z telefonu").font(.subheadline)
                    Text("Eksperymentalne. Płytka paruje się z telefonem i przekazuje jego powiadomienia; na desce OK rozwija treść, ◀ zamyka.")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            .tint(AppStyle.accent)
            if notifEnabled {
                Toggle(isOn: $notifMessagesOnly) {
                    Text("Tylko połączenia i wiadomości").font(.subheadline)
                }
                .tint(AppStyle.accent)
                Text(bikeLink.notifState.text)
                    .font(.caption2)
                    .foregroundColor(bikeLink.notifState == .ready ? .green : bikeLink.notifState.isProblem ? .orange : .secondary)
            }
            Button {
                overlay.post(DashNotification.demo(notifDemoCount), at: ProcessInfo.processInfo.systemUptime)
                notifDemoCount += 1
                renderDashboardPreview()
            } label: {
                Label("Pokaż próbne powiadomienie", systemImage: "bell.badge").font(.caption.bold())
            }
            .buttonStyle(.bordered)
        }
        .padding(.top, 4)
        .onChange(of: notifEnabled) { _, on in
            bikeLink.setNotifications(enabled: on, messagesOnly: notifMessagesOnly)
        }
        .onChange(of: notifMessagesOnly) { _, only in
            bikeLink.setNotifications(enabled: notifEnabled, messagesOnly: only)
        }
    }

    var diagBusy: Bool {
        if case .running = bikeLink.diagState { return true }
        return false
    }

    /// Aktualizacja programu płytki przez Bluetooth: przycisk, postęp i wynik.
    /// Osobno od liczb na żywo, bo w trakcie restartu płytki tamte znikają.
    @ViewBuilder
    var firmwareUpdateRow: some View {
        let target = BikeLinkManager.currentFirmware
        switch bikeLink.updateState {
        case .idle:
            if let t = bikeLink.live, !t.simulated, t.fwVersion < target {
                if bikeLink.updateSupported, FirmwareImage.bundled != nil {
                    let running = t.engineFresh && t.rpm > 0
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            bikeLink.startFirmwareUpdate()
                        } label: {
                            Label("Zaktualizuj płytkę do v\(target)", systemImage: "arrow.down.circle.fill")
                                .font(.subheadline.bold())
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppStyle.accent)
                        .disabled(running)
                        Text(running ? String(localized: "Zgaś silnik — płytka przyjmuje nowy program tylko na postoju.")
                                     : String(localized: "Trwa ok. minuty. Trzymaj telefon przy motocyklu i nie wyłączaj zapłonu."))
                            .font(.caption2).foregroundColor(.secondary)
                    }
                } else {
                    Text("Jest nowszy program płytki (v\(target)). Ta wersja płytki nie umie jeszcze aktualizacji przez Bluetooth — raz trzeba wgrać kablem: make fw-flash")
                        .font(.caption2)
                        .foregroundColor(.orange)
                }
            }
        case .starting:
            firmwareProgress(nil, String(localized: "Łączę się z płytką…"))
        case .sending(let p):
            firmwareProgress(p, String(format: String(localized: "Wysyłam program: %.0f%%"), p * 100))
        case .verifying:
            firmwareProgress(1, String(localized: "Płytka sprawdza podpis…"))
        case .restarting:
            firmwareProgress(nil, String(localized: "Płytka uruchamia nowy program…"))
        case .done(let v):
            HStack {
                Label("Płytka zaktualizowana do v\(v)", systemImage: "checkmark.circle.fill")
                    .font(.caption.bold()).foregroundColor(.green)
                Spacer()
                Button("OK") { bikeLink.clearUpdateResult() }.font(.caption)
            }
        case .failed(let why):
            VStack(alignment: .leading, spacing: 6) {
                Label(why, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2.bold()).foregroundColor(.orange)
                Button("OK") { bikeLink.clearUpdateResult() }.font(.caption)
            }
        }
    }

    func firmwareProgress(_ value: Double?, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let value { ProgressView(value: value).tint(AppStyle.accent) } else { ProgressView().tint(AppStyle.accent) }
            HStack {
                Text(text).font(.caption2).foregroundColor(.secondary)
                Spacer()
                if case .sending = bikeLink.updateState {
                    Button("Przerwij") { bikeLink.cancelFirmwareUpdate() }.font(.caption2)
                }
            }
        }
    }

    func bikeStat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.headline, design: .monospaced))
            Text(label).font(.system(size: 8, weight: .semibold)).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

}
