// ContentView+Screens.swift
// Cards of the dashboard screens: order and look, navigation, performance.
// (State lives in ContentView.swift; these are its extensions, split by area.)

import SwiftUI
import UIKit
import MapKit

extension ContentView {

    /// Ekrany w kolejności użytkownika (CSV z @AppStorage) + dopięcie nowych na końcu.
    func orderedScreens() -> [DashboardScreen] { Self.orderedScreens(screenOrderRaw) }

    /// Wspólne z joystickiem (▲▼ idą po tej samej kolejności co pasek ekranów w apce).
    static func orderedScreens(_ csv: String) -> [DashboardScreen] {
        var seen = Set<Int>()
        var raws = csv.split(separator: ",").compactMap { Int($0) }
            .filter { DashboardScreen(rawValue: $0) != nil && seen.insert($0).inserted }
        for s in DashboardScreen.allCases where !raws.contains(s.rawValue) { raws.append(s.rawValue) }
        return raws.compactMap { DashboardScreen(rawValue: $0) }
    }

    var screenCard: some View {
        let screens = orderedScreens()
        return VStack(alignment: .leading, spacing: 8) {
            CardHeader(String(localized: "Ekrany na desce"), icon: "rectangle.on.rectangle")

            Toggle(isOn: Binding(get: { isDark }, set: { setDashTheme(dark: $0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ciemna deska").font(.subheadline)
                    Text("Wyłącz na pełne słońce — jasne tło, ciemne cyfry")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            .tint(AppStyle.accent)

            HStack {
                Text("Kolor").font(.subheadline)
                Spacer()
                ThemePicker(theme: Binding(get: { DashTheme(rawValue: dashThemeRaw) ?? .red },
                                           set: { dashThemeRaw = $0.rawValue; renderDashboardPreview() }))
            }

            Button { showLayoutEditor = true } label: {
                LinkRow(title: String(localized: "Ułóż własną deskę"), icon: "square.grid.3x3.topleft.filled", tint: AppStyle.accent)
            }
            .buttonStyle(.plain)

            HStack {
                Text("Czcionka deski").font(.subheadline)
                Spacer()
                Picker("Czcionka deski", selection: Binding(
                    get: { DashFont(rawValue: dashFontRaw) ?? .rounded },
                    set: { dashFontRaw = $0.rawValue; renderer.dashFont = $0; renderDashboardPreview() })) {
                    ForEach(DashFont.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
            }

            Toggle(isOn: $ambientBG) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Żywe tło").font(.subheadline)
                    Text("Bardzo wolne, rozmyte plamy koloru w tle ekranów")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            .tint(AppStyle.accent)

            Text("Kolejność ekranów: przeciągnij uchwyt ☰ po prawej. Dotknięcie wiersza wybiera ekran.")
                .font(.caption).foregroundColor(.secondary)

            List(selection: Binding<DashboardScreen?>(
                get: { DashboardScreen(rawValue: activeScreen) },
                set: { if let s = $0 { setActiveScreen(s.rawValue) } }
            )) {
                ForEach(screens, id: \.self) { screen in
                    HStack(spacing: 10) {
                        Image(systemName: screen.icon)
                            .frame(width: 22)
                            .foregroundColor(activeScreen == screen.rawValue ? AppStyle.accent : .secondary)
                        Text(screen.title)
                            .font(.system(size: 14, weight: activeScreen == screen.rawValue ? .bold : .regular))
                    }
                    .tag(screen)
                    .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                    .listRowBackground(activeScreen == screen.rawValue
                                       ? AppStyle.accent.opacity(0.14) : AppStyle.inset)
                }
                .onMove { from, to in
                    var raws = screens.map { $0.rawValue }
                    raws.move(fromOffsets: from, toOffset: to)
                    screenOrderRaw = raws.map(String.init).joined(separator: ",")
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .listStyle(.plain)
            .frame(height: CGFloat(screens.count) * 54 + 6)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .tint(AppStyle.accent)
        }
        .card()
    }

    /// On the home screen while "My dash" is shown.
    var customCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(String(localized: "Moja deska"), icon: "square.grid.3x3.topleft.filled")
            Button { showLayoutEditor = true } label: {
                LinkRow(title: String(localized: "Zmień układ"), icon: "hand.draw", tint: AppStyle.accent)
            }
            .buttonStyle(.plain)
        }
        .card()
    }

    // MARK: — Navigation Card (turn-by-turn)

    var navCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CardHeader(String(localized: "Nawigacja"), icon: "location.north.line.fill")
                Spacer()
                Image(systemName: navManager.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(isOn: $navManager.voiceEnabled) {
                    Text("Zapowiedzi głosowe")
                }
                .labelsHidden().tint(AppStyle.accent)
            }

            if navManager.isActive {
                activeRoute
            } else {
                HStack(spacing: 6) {
                    TextField("Dokąd jedziemy?", text: $navSearchText)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.search)
                        .onSubmit { navManager.search(navSearchText, near: motion.lastLocationCoord) }
                    Button {
                        navManager.search(navSearchText, near: motion.lastLocationCoord)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppStyle.accent)
                }
                if !navManager.statusNote.isEmpty {
                    Text(navManager.statusNote).font(.caption).foregroundColor(.orange)
                }
                ForEach(navManager.searchResults.prefix(5), id: \.self) { item in
                    Button { openPlanner([NavStop(item)]) } label: {
                        PlaceRow(item: item).padding(10)
                            .background(AppStyle.inset, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                if navManager.searchResults.isEmpty, !navManager.recents.isEmpty { recentPlaces }

                HStack(spacing: 6) {
                    navButton("Zaplanuj trasę", "point.topleft.down.to.point.bottomright.curvepath") { openPlanner([]) }
                    navButton("Wczytaj GPX", "square.and.arrow.down") { showGPXImport = true }
                    navButton("Link z Map", "doc.on.clipboard") {
                        navManager.navigateToSharedLink(UIPasteboard.general.string ?? "", name: nil, from: motion.lastLocationCoord)
                    }
                }
                Text("Mapa i trasa idą przez LTE. Głos zapowiada manewry przez słuchawki lub interkom.")
                    .font(.system(size: 10)).foregroundColor(.secondary)
            }
        }
        .card()
    }

    /// The route being followed: what is next, how far, what stops are left.
    private var activeRoute: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                ManeuverIcon(maneuver: navManager.current?.maneuver ?? .straight)
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: FrameRenderer.navDistance(navManager.distanceToNext)).font(.title3.bold())
                    Text(navManager.nextInstruction).font(.subheadline).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            HStack {
                Text("→ \(navManager.destinationName)").font(.caption.bold()).lineLimit(1)
                Spacer()
                Text(String(format: String(localized: "Pozostało %.1f km · ≈ %d min"),
                            navManager.remainingDistance / 1000, Int(navManager.remainingTime / 60)))
                    .font(.caption).foregroundColor(.secondary)
            }
            if !navManager.statusNote.isEmpty {
                Text(navManager.statusNote).font(.caption).foregroundColor(.orange)
            }
            if navManager.stops.count > 1 {
                HStack {
                    Label("Najpierw: \(navManager.stops[0].name)", systemImage: "mappin").font(.caption).lineLimit(1)
                    Spacer()
                    Button("Pomiń przystanek") { navManager.skipStop() }.font(.caption.bold()).buttonStyle(.bordered)
                }
            }
            Button(role: .destructive) { navManager.stop() } label: {
                Label("Zakończ nawigację", systemImage: "xmark.circle")
                    .font(.caption.bold()).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.bordered).tint(.red)
        }
        .padding(10)
        .background(AppStyle.inset, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var recentPlaces: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("OSTATNIE CELE").font(.caption2.bold()).foregroundColor(.secondary).padding(.bottom, 4)
            ForEach(navManager.recents) { place in
                Button { openPlanner([place]) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "clock.arrow.circlepath").font(.caption).foregroundColor(.secondary)
                        Text(place.name).font(.subheadline).foregroundColor(.primary).lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption2).foregroundColor(.secondary)
                    }
                    .padding(.vertical, 8).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Usuń z listy", systemImage: "trash", role: .destructive) { navManager.forgetRecent(place) }
                }
            }
        }
    }

    private func navButton(_ title: LocalizedStringKey, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.body)
                Text(title).font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .buttonStyle(.bordered).tint(.secondary)
    }

    func openPlanner(_ stops: [NavStop]) {
        routePlanner = RoutePlanner(stops: stops, origin: motion.lastLocationCoord)
    }

    /// A GPX file picked in the app or opened from Files, Mail or another app.
    func openGPX(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let gpx = GPXFile(data) else {
            navManager.statusNote = String(localized: "To nie jest plik GPX z trasą.")
            return
        }
        routePlanner = RoutePlanner(gpx: gpx, fileName: url.deletingPathExtension().lastPathComponent,
                                    origin: motion.lastLocationCoord)
    }

    /// Sets off and shows a navigation screen on the dash (stays on it, if one is already there).
    func startPlanned(_ planner: RoutePlanner) {
        planner.start(navManager)
        if activeScreen != DashboardScreen.navigation.rawValue && activeScreen != DashboardScreen.navClassic.rawValue {
            setActiveScreen(lastNavScreen)
        }
    }

    // MARK: — Performance Card (historia pomiarów)

    var perfCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CardHeader(String(localized: "Pomiary osiągów"), icon: "stopwatch")
                Spacer()
                if !perfMeter.runs.isEmpty {
                    Button { perfMeter.clearRuns() } label: {
                        Image(systemName: "trash").font(.caption)
                    }.tint(.red)
                }
            }

            Text("Zatrzymaj się i rusz — pomiar startuje automatycznie. GPS + akcelerometr telefonu, zero zależności od motocykla.")
                .font(.caption).foregroundColor(.secondary)

            if perfMeter.runs.isEmpty {
                Text("Brak przejazdów. Wybierz ekran Pomiary, wystartuj ze stania.")
                    .font(.caption).foregroundColor(.secondary).padding(.vertical, 6)
            } else {
                ForEach(perfMeter.runs.prefix(6)) { run in
                    HStack(spacing: 8) {
                        Text(perfRunDate(run.date))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                            .frame(width: 74, alignment: .leading)
                        perfChip("0-100", run.zeroTo100)
                        perfChip("¼mi", run.quarterMile)
                        Spacer()
                        Text("\(Int(run.maxSpeed)) km/h")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundColor(.cyan)
                    }
                    .padding(.vertical, 4).padding(.horizontal, 8)
                    .background(AppStyle.inset).cornerRadius(6)
                }
            }
        }
        .card()
    }

    func perfChip(_ label: String, _ t: Double?) -> some View {
        HStack(spacing: 3) {
            Text(label).font(.system(size: 9)).foregroundColor(.secondary)
            Text(t == nil ? "—" : String(format: "%.2fs", t!))
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(t == nil ? .secondary : .green)
        }
    }

    func perfRunDate(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "dd.MM HH:mm"; return f.string(from: d)
    }

}
