// ContentView+Bindings.swift
// Joystick bindings per screen and the d-pad picker.
// (State lives in ContentView.swift; these are its extensions, split by area.)

import SwiftUI

extension ContentView {

    // MARK: — Keybindy ekranu (per-ekran mapowanie joysticka)

    /// What a double click does — the same on every screen.
    func doubleActionLabel(_ s: DashboardScreen) -> String? {
        String(localized: "Szybkie menu na desce")
    }

    /// Przyjazna nazwa przycisku (Góra/Dół/...) — bez hex.
    func buttonName(_ keyId: UInt8) -> String {
        if keyId == 0 { return "—" }
        return JoyButton(rawValue: keyId)?.label ?? String(localized: "Klawisz \(Int(keyId))")
    }

    /// Przypisuje keyId do akcji lub slotu „goto".
    func assignKey(_ keyId: UInt8, to bindId: String) {
        if bindId.hasPrefix("goto.") {
            let p = bindId.split(separator: ".")
            if p.count == 3, let scr = Int(p[1]), let slot = Int(p[2]) {
                KeyBindings.setGotoKey(keyId, screen: scr, slot: slot)
            }
        } else if bindId.hasPrefix("dbl.") {
            let p = bindId.split(separator: ".")
            if p.count == 2, let scr = Int(p[1]) {
                KeyBindings.setDoubleKey(keyId, screen: scr)
            }
        } else {
            KeyBindings.setActionKey(keyId, actionId: bindId)
        }
        joyState.bindingsRevision &+= 1
    }

    var bindingsCard: some View {
        let scr = DashboardScreen(rawValue: activeScreen) ?? .classic
        let _ = joyState.bindingsRevision   // zależność → odświeżenie po zmianie bindu
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                CardHeader(String(localized: "Keybindy: \(scr.title)"), icon: "gamecontroller.fill")
                Spacer()
                Button { KeyBindings.resetAll(); joyState.bindingsRevision &+= 1 } label: {
                    Text("Reset").font(.caption.bold()).foregroundColor(.red)
                }
            }
            Text("Kliknij przycisk po prawej i wybierz z grafiki joysticka. Zapisuje się od razu, osobno dla każdego ekranu.")
                .font(.caption).foregroundColor(.secondary)

            // Akcje tego ekranu
            ForEach(scr.actions) { action in
                bindingRow(label: action.label,
                           keyId: KeyBindings.key(for: action),
                           bindId: action.id, accent: .blue)
            }

            if let dblLbl = doubleActionLabel(scr) {
                HStack(spacing: 8) {
                    Image(systemName: "hand.tap.fill").font(.caption2).foregroundColor(.orange)
                    Text("2× kliknięcie = \(dblLbl)")
                        .font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
                    bindButton(keyId: KeyBindings.doubleKey(screen: activeScreen),
                               bindId: "dbl.\(activeScreen)", title: String(localized: "Podwójne kliknięcie"), accent: .orange)
                }
                Text("Back na motocyklu wychodzi z mySPIN — nie użyjemy go. Zamiast tego 2× szybko wybrany guzik.")
                    .font(.system(size: 10)).foregroundColor(.secondary)
            }

            Divider()
            Text("Przejdź do ekranu (opcjonalne skróty):")
                .font(.caption.bold()).foregroundColor(.secondary)

            ForEach(0..<2, id: \.self) { slot in
                gotoRow(slot: slot)
            }
        }
        .card()
    }

    /// Przycisk pokazujący przypisany klawisz — tap otwiera grafikę wyboru.
    func bindButton(keyId: UInt8, bindId: String, title: String, accent: Color) -> some View {
        Button {
            pickerBind = BindPick(bind: bindId, title: title)
        } label: {
            HStack(spacing: 5) {
                Text(buttonName(keyId)).font(.system(size: 12, weight: .semibold))
                Image(systemName: "pencil").font(.system(size: 9))
            }
            .foregroundColor(keyId == 0 ? .secondary : accent)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background((keyId == 0 ? Color(.systemGray5) : accent.opacity(0.15)))
            .cornerRadius(7)
        }
        .buttonStyle(.plain)
    }

    func bindingRow(label: String, keyId: UInt8, bindId: String, accent: Color) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading)
            bindButton(keyId: keyId, bindId: bindId, title: label, accent: accent)
        }
    }

    func gotoRow(slot: Int) -> some View {
        let bindId = "goto.\(activeScreen).\(slot)"
        let key = KeyBindings.gotoKey(screen: activeScreen, slot: slot)
        return HStack(spacing: 6) {
            Image(systemName: "arrowshape.turn.up.right.fill")
                .font(.caption2).foregroundColor(.indigo)
            Picker("", selection: Binding(
                get: { KeyBindings.gotoTarget(screen: activeScreen, slot: slot) },
                set: { KeyBindings.setGotoTarget($0, screen: activeScreen, slot: slot); joyState.bindingsRevision &+= 1 }
            )) {
                ForEach(orderedScreens(), id: \.self) { s in
                    Text(s.title).tag(s.rawValue)
                }
            }
            .pickerStyle(.menu).font(.system(size: 11))
            Spacer()
            bindButton(keyId: key, bindId: bindId, title: String(localized: "Przejdź do ekranu"), accent: .indigo)
        }
    }

    // MARK: — Grafika wyboru przycisku joysticka (d-pad)

    func joyButtonPicker(_ pick: BindPick) -> some View {
        func btn(_ b: JoyButton) -> some View {
            Button {
                assignKey(b.rawValue, to: pick.bind); pickerBind = nil
            } label: {
                Text(b.label)
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 92, height: 48)
                    .background(Color.blue.opacity(0.18))
                    .foregroundColor(.blue)
                    .cornerRadius(12)
            }
        }
        return VStack(spacing: 18) {
            VStack(spacing: 4) {
                Text("Wybierz przycisk").font(.headline)
                Text(pick.title).font(.subheadline).foregroundColor(.secondary)
            }
            // Układ jak prawdziwy d-pad
            VStack(spacing: 10) {
                btn(.up)
                HStack(spacing: 10) { btn(.left); btn(.ok); btn(.right) }
                btn(.down)
                btn(.back)
            }
            HStack(spacing: 12) {
                Button("Wyczyść", role: .destructive) {
                    assignKey(0, to: pick.bind); pickerBind = nil
                }
                Button("Anuluj") { pickerBind = nil }
            }
            .font(.callout)
            .padding(.top, 4)
        }
        .padding(24)
    }

}
