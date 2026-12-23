// ContentView+Home.swift
// Home screen: header, dash preview, connection pills, live values, screens, music.
// (State lives in ContentView.swift; these are its extensions, split by area.)

import SwiftUI
import UIKit

extension ContentView {

    var leanCardLabel: String {
        let l = motion.leanAngleDeg
        if l < -1.5 { return "← L" }
        if l >  1.5 { return "R →" }
        return "LEAN"
    }

    var leanCardColor: Color {
        let l = motion.leanAngleDeg
        if l < -1.5 { return .blue }
        if l >  1.5 { return .red }
        return .secondary
    }

    var compassLabel: String {
        let d = motion.headingDeg
        guard d >= 0 else { return "—" }
        let dirs = ["N","NE","E","SE","S","SW","W","NW"]
        return dirs[Int((d + 22.5) / 45.0) % 8]
    }

    // MARK: — Ekran główny: podgląd deski, stan połączeń, dane na żywo

    /// Nagłówek aplikacji: znak, nazwa, wersja z ważnością podpisu i wejście do ustawień.
    /// Wersja zostaje na widoku — po niej widać, która kompilacja jest na telefonie.
    var appHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "motorcycle.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(
                    LinearGradient(colors: [Color(red: 1.0, green: 0.30, blue: 0.26), AppStyle.accent,
                                            Color(red: 0.55, green: 0.03, blue: 0.10)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: AppStyle.accent.opacity(0.35), radius: 8, y: 4)

            VStack(alignment: .leading, spacing: 1) {
                Text("SpinMyCan")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                HStack(spacing: 6) {
                    Text(Self.appVersion)
                    if let exp = ProvisioningInfo.shortLabel {
                        Text("·")
                        Text("podpis \(exp)")
                            .foregroundStyle(ProvisioningInfo.isExpiringSoon ? Color.red : Color.secondary)
                    }
                }
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button { openSettings() } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .background(AppStyle.cardBackground, in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .padding(.bottom, 2)
    }

    /// Podgląd tego, co widać (albo będzie widać) na wyświetlaczu motocykla.
    var heroCard: some View {
        VStack(spacing: 10) {
            ZStack {
                Color.black
                if let img = dashboardImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(864.0 / 320.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack(spacing: 6) {
                Circle()
                    .fill(session.tcpState.isConnected ? Color.green : Color.gray.opacity(0.5))
                    .frame(width: 7, height: 7)
                Text(session.tcpState.isConnected
                     ? String(localized: "Na wyświetlaczu motocykla · \(session.framesSent) klatek")
                     : String(localized: "Podgląd — tak będzie wyglądać deska"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button {
                    setDashTheme(dark: !isDark)
                } label: {
                    Image(systemName: isDark ? "sun.max.fill" : "moon.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isDark ? .yellow : .indigo)
                        .frame(width: 32, height: 28)
                        .background(AppStyle.inset, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
        }
        .card(padding: 10)
    }

    /// Połączenie z wyświetlaczem motocykla jednym zdaniem (szczegóły w diagnostyce).
    var bikeStatus: (text: String, color: Color) {
        switch session.tcpState {
        case .connected:                return (String(localized: "Obraz leci"), .green)
        case .connecting, .handshaking: return (String(localized: "Łączę…"), .yellow)
        default:                        break
        }
        if bt.state.isActive { return (String(localized: "Bluetooth OK"), .yellow) }
        if case .failed = bt.state { return (String(localized: "Błąd Bluetooth"), .red) }
        return (String(localized: "Niepołączony"), .gray)
    }

    var canStatus: (text: String, color: Color) {
        guard bikeLinkOn else { return (String(localized: "Wyłączony"), .gray) }
        switch bikeLink.state {
        case .connected:
            if bikeLink.live?.simulated == true { return (String(localized: "Symulacja"), .orange) }
            return ((bikeLink.live?.busFps ?? 0) > 0 ? String(localized: "Dane płyną") : String(localized: "Połączony"), .green)
        case .connecting:        return (String(localized: "Łączę…"), .yellow)
        case .searching:         return (String(localized: "Czeka na zapłon"), .gray)
        case .bluetoothOff:      return (String(localized: "Bluetooth wył."), .red)
        case .unauthorized:      return (String(localized: "Brak zgody"), .red)
        case .unsupported, .off: return (String(localized: "Niedostępny"), .gray)
        }
    }

    /// Trzy pigułki: wyświetlacz motocykla, mostek CAN, GPS. Tapnięcie otwiera szczegóły.
    var statusPills: some View {
        HStack(spacing: 8) {
            Button { openSettings(at: "bt") } label: {
                StatusPill(icon: "display", title: String(localized: "DESKA"), value: bikeStatus.text, color: bikeStatus.color)
            }
            Button { openSettings(at: "can") } label: {
                StatusPill(icon: "cable.connector", title: "CAN", value: canStatus.text, color: canStatus.color)
            }
            Button { openSettings(at: "sensors") } label: {
                StatusPill(icon: "location.fill", title: "GPS",
                           value: motion.gpsAccuracy > 0 ? String(format: "±%.0f m", motion.gpsAccuracy) : String(localized: "Brak sygnału"),
                           color: gpsStatusColor)
            }
        }
        .buttonStyle(.plain)
    }

    /// Motocykl podał swoją sieć WiFi, a obraz jeszcze nie leci — trzeba do niej dołączyć.
    var wifiHintCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(String(localized: "Dołącz do WiFi motocykla"), icon: "wifi", tint: .green)
            Text("Motocykl czeka w sieci \(wifiSSID ?? ""). Hasło skopiuję do schowka — wybierz tę sieć w ustawieniach i wklej.")
                .font(.caption).foregroundColor(.secondary)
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
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
        }
        .card()
    }

    /// Skąd idzie przechył — mały znaczek w nagłówku „Na żywo" (jak na desce).
    @ViewBuilder var leanSourceBadge: some View {
        if let src = Self.leanSource(enabled: bikeLinkOn, fromBike: motion.leanFromBike,
                                     simulated: bikeLink.live?.simulated == true) {
            let (text, color): (String, Color) = src == .bike ? ("CAN", .green)
                : (src == .simulated ? ("SIM", .orange) : (String(localized: "TELEFON"), .secondary))
            Text(text)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(color)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(color.opacity(0.14), in: Capsule())
        }
    }

    /// Prędkość, przechył, bieg i rekordy — to, na co patrzy się najczęściej.
    var liveCard: some View {
        let lean = motion.leanAngleDeg
        let engine = bikeLink.live.flatMap { $0.engineFresh ? $0 : nil }
        return VStack(alignment: .leading, spacing: 14) {
            CardHeader(String(localized: "Na żywo"), icon: "speedometer") {
                leanSourceBadge
                Button { motion.resetStats() } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 28)
                        .background(AppStyle.inset, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 0) {
                StatTile(label: "KM/H", value: "\(Int(motion.speedKmh))", big: true)
                Divider().frame(height: 44)
                StatTile(label: lean < -1.5 ? String(localized: "PRZECHYŁ W LEWO") : (lean > 1.5 ? String(localized: "PRZECHYŁ W PRAWO") : String(localized: "PRZECHYŁ")),
                         value: String(format: "%.0f°", abs(lean)), color: leanCardColor, big: true)
                if let e = engine {
                    Divider().frame(height: 44)
                    StatTile(label: String(localized: "\(e.rpm) OBR/MIN"), value: e.gear == 0 ? "N" : "\(e.gear)",
                             color: e.gear == 0 ? .green : .primary, big: true)
                }
            }

            HStack(spacing: 0) {
                StatTile(label: "MAX KM/H", value: "\(Int(motion.maxSpeedKmh))")
                StatTile(label: "MAX L", value: String(format: "%.0f°", motion.maxLeanLeft), color: .blue)
                StatTile(label: String(localized: "MAX P"), value: String(format: "%.0f°", motion.maxLeanRight), color: .red)
                StatTile(label: String(localized: "PRZECIĄŻENIE"), value: String(format: "%.1f", motion.gForce), unit: "g",
                         color: motion.gForce > 1.0 ? .orange : .primary)
            }
            .padding(.vertical, 10)
            .background(AppStyle.inset, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            // Zero przechyłu ustawia się tylko dla telefonu — czujnik motocykla go nie potrzebuje.
            if !motion.leanFromBike {
                HStack(spacing: 8) {
                    Button {
                        motion.startCalibration()
                    } label: {
                        Label(motion.calibrationCountdown >= 0 ? String(localized: "Zero za \(motion.calibrationCountdown) s")
                              : (motion.calibrationCountdown == -2 ? String(localized: "Skalibrowano") : String(localized: "Wyzeruj przechył")),
                              systemImage: motion.calibrationCountdown == -2 ? "checkmark" : "scope")
                            .frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .disabled(motion.calibrationCountdown != -1)

                    if motion.hasGarageCal {
                        Button {
                            motion.calibrateFromGarage()
                        } label: {
                            Label("Zero z garażu", systemImage: "house.fill")
                                .frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .font(.caption.weight(.semibold))
                .tint(.secondary)
            }
        }
        .card()
    }

    func screenShortTitle(_ s: DashboardScreen) -> String {
        switch s {
        case .classic:     return String(localized: "Klasyczny")
        case .lean:        return String(localized: "Przechył")
        case .snake:       return "Snake"
        case .navigation:  return String(localized: "Nawigacja")
        case .performance: return String(localized: "Pomiary")
        case .video:       return String(localized: "Wideo")
        case .navClassic:  return String(localized: "Mapa + deska")
        case .disco:       return "Disco"
        case .memories:    return String(localized: "Wspomnienia")
        case .hacker:      return String(localized: "Terminal")
        case .custom:      return String(localized: "Moja deska")
        }
    }

    /// Szybki wybór ekranu deski — poziomy pasek w kolejności ustawionej w ustawieniach.
    var screenStrip: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(String(localized: "Ekran na desce"), icon: "rectangle.on.rectangle") {
                Button { openSettings(at: "display") } label: {
                    Text("Kolejność")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(orderedScreens(), id: \.self) { screen in
                            let on = activeScreen == screen.rawValue
                            Button { setActiveScreen(screen.rawValue) } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: screen.icon)
                                        .font(.system(size: 18, weight: .semibold))
                                    Text(screenShortTitle(screen))
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                }
                                .frame(width: 92, height: 64)
                                .foregroundStyle(on ? Color.white : Color.primary)
                                .background(on ? AnyShapeStyle(AppStyle.accent.gradient) : AnyShapeStyle(AppStyle.inset),
                                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .id(screen)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.horizontal, -16)   // pasek od krawędzi do krawędzi karty
                .onAppear { proxy.scrollTo(DashboardScreen(rawValue: activeScreen), anchor: .center) }
                .onChange(of: activeScreen) { _, new in
                    withAnimation { proxy.scrollTo(DashboardScreen(rawValue: new), anchor: .center) }
                }
            }
        }
        .card()
    }

    /// Co teraz gra (system albo Spotify) — tylko gdy coś gra.
    @ViewBuilder var musicCard: some View {
        let useSpotify = nowPlaying.title.isEmpty && !spotify.title.isEmpty
        let title = useSpotify ? spotify.title : nowPlaying.title
        let artist = useSpotify ? spotify.artist : nowPlaying.artist
        let art = useSpotify ? spotify.artwork : nowPlaying.artwork
        if !title.isEmpty {
            HStack(spacing: 12) {
                Group {
                    if let art {
                        Image(uiImage: art).resizable().scaledToFill()
                    } else {
                        ZStack {
                            AppStyle.inset
                            Image(systemName: "music.note").foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: 46, height: 46)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Image(systemName: "waveform")
                    .foregroundStyle(.green)
            }
            .card(padding: 12)
        }
    }

}
