// ContentView+Settings.swift
// Settings sheet and the cards about the app and the connection.
// (State lives in ContentView.swift; these are its extensions, split by area.)

import SwiftUI
import UIKit

extension ContentView {

    // MARK: — BT + WiFi Card (scalona)

    /// Opcje automatycznego nagrywania tras (ustawienia).
    var recordingOptionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(String(localized: "Nagrywanie tras"), icon: "record.circle")

            Toggle(isOn: $autoRecord) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Nagrywaj trasę automatycznie")
                        .font(.subheadline)
                    Text("Start po połączeniu z motocyklem, pauza gdy połączenie zniknie, wznowienie po powrocie")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .tint(AppStyle.accent)

            Toggle(isOn: $skipIdlePoints) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Pomijaj postój bez motocykla")
                        .font(.subheadline)
                    Text("Postój z połączonym motocyklem (światła, korek) zapisuje się normalnie. Pomijany jest tylko postój bez połączenia")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .tint(AppStyle.accent)

            Toggle(isOn: $requireBT) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Wyniki tylko z motocyklem")
                        .font(.subheadline)
                    Text("Auto-nagrywanie rusza tylko wtedy, gdy telefon jest połączony z motocyklem")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .tint(AppStyle.accent)
        }
        .card()
    }

    var btCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            // ── Bluetooth ──
            CardHeader(String(localized: "Bluetooth motocykla"), icon: "dot.radiowaves.left.and.right", tint: .blue)

            HStack {
                Circle().fill(btColor).frame(width: 8, height: 8)
                Text(bt.state.label).font(.subheadline)
                Spacer()
            }

            HStack(spacing: 8) {
                Button("Start BT") { bt.start() }
                    .buttonStyle(.bordered)
                    .disabled(bt.state.isActive)
                Button("Stop BT") { bt.stop() }
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .disabled(!bt.state.isActive)
            }

            Divider()

            // ── WiFi motocykla (inline) ──
            CardHeader(String(localized: "WiFi motocykla"), icon: "wifi", tint: .blue)

            if let ssid = wifiSSID {
                // SSID + hasło w jednym wierszu
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(ssid)
                            .font(.system(.subheadline, design: .monospaced).bold())
                        Spacer()
                        if let pw = wifiPassword {
                            Button {
                                UIPasteboard.general.string = pw
                                wifiConnectStatus = String(localized: "✅ Skopiowano hasło")
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .font(.caption)
                        }
                    }
                    if let pw = wifiPassword {
                        Text("Hasło: \(pw)")
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .padding(8)
                .background(AppStyle.inset)
                .cornerRadius(6)

                if let status = wifiConnectStatus {
                    Text(status).font(.caption).foregroundColor(.green)
                }

                Button {
                    if let pw = wifiPassword {
                        UIPasteboard.general.string = pw
                        wifiConnectStatus = String(localized: "✅ Hasło w schowku — wybierz \(wifiSSID ?? "") i wklej")
                    }
                    if let url = URL(string: "App-Prefs:root=WIFI"),
                       UIApplication.shared.canOpenURL(url) {
                        UIApplication.shared.open(url)
                    } else if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                } label: {
                    Label("Otwórz ustawienia WiFi", systemImage: "wifi.circle.fill")
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(wifiPassword == nil)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "wifi.slash").foregroundColor(.secondary)
                    Text(wifiStatusLabel).font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .card()
    }

    var wifiStatusLabel: String {
        switch bt.state {
        case .wlanState(let s): return String(localized: "Stan WiFi: \(s)")
        case .handshaking:      return String(localized: "Czekam na WiFi od motocykla...")
        default:                return String(localized: "Brak danych WiFi — uruchom BT najpierw")
        }
    }

    // MARK: — TCP Card

    var tcpCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader(String(localized: "Przesył obrazu (TCP)"), icon: "network", tint: .blue)

            HStack {
                Circle()
                    .fill(tcpColor)
                    .frame(width: 8, height: 8)
                Text(session.tcpState.label)
                    .font(.subheadline)
                Spacer()
                Text("\(Int(session.displaySize.width))×\(Int(session.displaySize.height))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            HStack {
                Spacer()
                Button(action: toggleTCP) {
                    Label(
                        session.tcpState.isConnected ? String(localized: "Rozłącz") : String(localized: "Połącz TCP"),
                        systemImage: session.tcpState.isConnected ? "xmark.circle" : "bolt.horizontal"
                    )
                    .font(.caption.bold())
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(session.tcpState.isConnected ? .red : .blue)
            }

            // Format klatki — ustalony z pcapng (26-byte header + JPEG)
            HStack {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .font(.caption)
                Text("Format: 26B header + JPEG (z pcapng)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .card()
    }

    // MARK: — Motion Card (GPS + IMU z telefonu)

    var sensorsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(String(localized: "Czujniki telefonu"), icon: "location.fill") {
                HStack(spacing: 5) {
                    Circle().fill(gpsStatusColor).frame(width: 8, height: 8)
                    Text(gpsStatusText).font(.caption).foregroundColor(.secondary)
                }
            }

            // ── Prędkość + Lean ──
            HStack(spacing: 0) {
                MiniTelValue(label: "km/h",
                             value: "\(Int(motion.speedKmh))",
                             color: motion.speedKmh > 0 ? .cyan : .secondary)
                Divider().frame(height: 36)
                MiniTelValue(label: "MAX km/h",
                             value: "\(Int(motion.maxSpeedKmh))",
                             color: .gray)
                Divider().frame(height: 36)
                MiniTelValue(label: leanCardLabel,
                             value: String(format: "%.1f°", abs(motion.leanAngleDeg)),
                             color: leanCardColor)
                Divider().frame(height: 36)
                MiniTelValue(label: "G-force",
                             value: String(format: "%.1fg", motion.gForce),
                             color: motion.gForce > 1.0 ? .orange : (motion.gForce > 0.4 ? .white : .secondary))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(AppStyle.inset)
            .cornerRadius(8)

            // ── Max Lean + Statystyki ──
            HStack(spacing: 0) {
                MiniTelValue(label: "MAX L",
                             value: String(format: "%.1f°", motion.maxLeanLeft),
                             color: .blue)
                Divider().frame(height: 36)
                MiniTelValue(label: "MAX R",
                             value: String(format: "%.1f°", motion.maxLeanRight),
                             color: .red)
                Divider().frame(height: 36)
                MiniTelValue(label: "HDG",
                             value: compassLabel,
                             color: motion.headingDeg >= 0 ? .white : .secondary)
                Divider().frame(height: 36)
                MiniTelValue(label: "SESSION",
                             value: motionFmtTime(motion.sessionSec),
                             color: motion.isActive ? .green : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(AppStyle.inset)
            .cornerRadius(8)

            // ── Przyciski ──
            HStack(spacing: 8) {
                Button {
                    if motion.isActive { motion.stop(); sensorsManuallyStopped = true }
                    else               { motion.start(); sensorsManuallyStopped = false }
                } label: {
                    Label(motion.isActive ? "Stop" : "Start",
                          systemImage: motion.isActive ? "stop.fill" : "play.fill")
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(motion.isActive ? .red : .green)

                Button { motion.resetStats() } label: {
                    Label("Zeruj MAX", systemImage: "arrow.counterclockwise")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(.secondary)

                Button {
                    motion.startCalibration()
                } label: {
                    Label("Zeruj kąt", systemImage: "scope")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .tint(.orange)
                .disabled(motion.calibrationCountdown != -1)

            }
            .font(.caption.bold())

            // ── Kalibracja dwupunktowa (garaż ↔ pion) — ustawiana raz, więc zwinięta ──
            DisclosureGroup(isExpanded: $showTwoPointCal) {
                VStack(alignment: .leading, spacing: 8) {
                    // Codzienny 1-klik: moto w pozycji garażowej (nóżka + kierownica max L)
                    Button {
                        motion.calibrateFromGarage()
                    } label: {
                        Label("Kalibruj z garażu", systemImage: "house.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).tint(.purple)
                    .disabled(!motion.hasGarageCal)
                    Text("Codziennie: motocykl na nóżce + kierownica maksymalnie w lewo → 1 klik → po wyprostowaniu idealne zero.")
                        .font(.system(size: 10)).foregroundColor(.secondary)

                    // Pomiary wzorcowe (raz)
                    HStack(spacing: 8) {
                        Button { motion.captureGarageRef() } label: {
                            Label("Zmierz garaż (A)", systemImage: "1.circle")
                                .frame(maxWidth: .infinity).padding(.vertical, 5)
                        }.buttonStyle(.bordered).tint(.purple)
                        Button { motion.captureUprightRef() } label: {
                            Label("Zmierz pion (B)", systemImage: "2.circle")
                                .frame(maxWidth: .infinity).padding(.vertical, 5)
                        }.buttonStyle(.bordered).tint(.purple)
                    }
                    .font(.caption.bold())
                    Button { motion.recomputeCalDelta() } label: {
                        Label("Przelicz różnicę (B − A)", systemImage: "equal.circle")
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                    }.buttonStyle(.bordered).tint(.purple).font(.caption.bold())

                    // 3 zmienne — edytowalne
                    calField(String(localized: "Garaż (A)"), $motion.calGarageRaw)
                    calField(String(localized: "Pion (B)"),  $motion.calUprightRaw)
                    calField(String(localized: "Różnica Δ"), $motion.calDelta)
                }
                .padding(.top, 8)
            } label: {
                Text("Kalibracja dwupunktowa (garaż ↔ pion)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .tint(.secondary)
        }
        .card()
    }

    // Computed helpers dla motionCard
    var gpsStatusColor: Color {
        let a = motion.gpsAccuracy
        if a < 0 { return .gray }
        if a < 20 { return .green }
        if a < 60 { return .yellow }
        return .red
    }

    var gpsStatusText: String {
        guard motion.gpsAccuracy > 0 else { return String(localized: "Brak GPS") }
        return String(format: "GPS %.0fm", motion.gpsAccuracy)
    }

    /// Edytowalne pole jednej zmiennej kalibracji (w stopniach).
    func calField(_ label: String, _ value: Binding<Double>) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 12)).frame(width: 96, alignment: .leading)
            TextField("0.0", value: value, format: .number.precision(.fractionLength(1)))
                .keyboardType(.numbersAndPunctuation)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13, design: .monospaced))
                .frame(maxWidth: .infinity)
            Text("°").font(.caption).foregroundColor(.secondary)
        }
    }

    func motionFmtTime(_ s: Int) -> String {
        let h = s/3600, m = (s%3600)/60, ss = s%60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, ss)
                     : String(format: "%02d:%02d", m, ss)
    }

    func openSettings(at anchor: String? = nil) {
        settingsAnchor = anchor
        showSettings = true
    }

    // MARK: — Ustawienia i diagnostyka (arkusz)

    var settingsSheet: some View {
        NavigationView {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 14) {
                        SectionTitle(String(localized: "Deska na motocyklu"))
                        screenCard.id("display")
                        bindingsCard.id("keys")

                        SectionTitle(String(localized: "Jazda"))
                        recordingOptionsCard.id("recording")
                        RouteCloudCard().id("cloud")
                        sensorsCard.id("sensors")

                        SectionTitle(String(localized: "Dane z motocykla"))
                        bikeLinkCard.id("can")
                        SafetyCard(fall: fallAlarm, alertsOn: $dashAlertsOn, contact: $fallContact) {
                            overlay.post(DashNotification(uid: 0xEEEE_0001, category: DashAlerts.category(.coolant), appId: "alert.coolant",
                                                          appName: String(localized: "Ostrzeżenie"), title: String(localized: "Silnik się przegrzewa: \(118)°C"),
                                                          message: String(localized: "Zjedź i daj mu ostygnąć. Nie odkręcaj korka chłodnicy, dopóki jest gorący.")),
                                         at: ProcessInfo.processInfo.systemUptime, force: true)
                        }
                        .id("safety")
                        TyreCard(tyres: tyres).id("tyres")

                        SectionTitle(String(localized: "Muzyka"))
                        spotifyCard.id("spotify")

                        SectionTitle(String(localized: "Diagnostyka połączenia"))
                        btCard.id("bt")
                        tcpCard.id("tcp")

                        SectionTitle(String(localized: "Aplikacja"))
                        LanguageCard().id("language")
                        liveActivityCard.id("island")
                        aboutCard.id("about")
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
                .background(AppStyle.pageBackground)
                .onAppear {
                    guard let anchor = settingsAnchor else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        withAnimation { proxy.scrollTo(anchor, anchor: .top) }
                    }
                }
            }
            .navigationTitle("Ustawienia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    BackButton { showSettings = false }
                }
            }
            .fullScreenCover(item: $pickerBind) { pick in joyButtonPicker(pick) }
            .fullScreenCover(isPresented: $showBusViewer) {
                BusViewerView(link: bikeLink, loggingOn: canRawLog, phoneLean: motion.phoneLeanDeg)
            }
        }
    }

    var liveActivityCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader("Dynamic Island", icon: "capsule.fill", tint: .orange) {
                Toggle("", isOn: $liveActivityOn).labelsHidden()
            }
            Text("Logo apki i prędkość w wyspie, a po rozwinięciu i na ekranie blokady bieg, obroty, płyn, przechył i stan deski. Pojawia się po otwarciu apki.")
                .font(.caption).foregroundColor(.secondary)
            if let err = RideLiveActivityManager.shared.lastError {
                Text("iOS nie pozwolił: \(err)").font(.caption2).foregroundColor(.orange)
            }
        }
        .card()
    }

    var aboutCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader("SpinMyCan", icon: "info.circle.fill", tint: .gray) {
                Text(Self.appVersion)
                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if let exp = ProvisioningInfo.shortLabel {
                HStack {
                    Text("Podpis aplikacji ważny jeszcze").font(.subheadline)
                    Spacer()
                    Text(exp)
                        .font(.system(.subheadline, design: .monospaced))
                        .foregroundColor(ProvisioningInfo.isExpiringSoon ? .red : .secondary)
                }
                Text("Darmowe konto Apple podpisuje apkę na 7 dni. Odświeżenie na Macu: make refresh")
                    .font(.caption2).foregroundColor(.secondary)
            }
        }
        .card()
    }

    // MARK: — Kolory

    var btColor: Color {
        switch bt.state {
        case .wlanState("CONNECTED"), .wlanState("READY"): return .green
        case .sessionOpen, .handshaking:                   return .yellow
        case .failed:                                      return .red
        default:                                           return .gray
        }
    }

    var tcpColor: Color {
        switch session.tcpState {
        case .connected:            return .green
        case .connecting,
             .handshaking:         return .yellow
        case .failed:               return .red
        default:                    return .gray
        }
    }

}

// MARK: — MiniTelValue

struct MiniTelValue: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .black, design: .rounded))
                .foregroundColor(color)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(AppStyle.animateNumbers ? .numericText() : .identity)
                .animation(AppStyle.animateNumbers ? .easeOut(duration: 0.3) : nil, value: value)
            Text(label)
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(.secondary)
                .tracking(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }
}
