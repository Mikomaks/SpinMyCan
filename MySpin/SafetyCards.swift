// SafetyCards.swift
// Settings: warnings on the dash, fall detection, tyre sensors.

import SwiftUI
import Combine

struct SafetyCard: View {
    @ObservedObject var fall: FallAlarm
    @Binding var alertsOn: Bool
    @Binding var contact: String
    @AppStorage("fallAlarm") private var fallOn = false
    let testAlert: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(String(localized: "Ostrzeżenia i bezpieczeństwo"), icon: "exclamationmark.triangle.fill", tint: .orange)

            Toggle(isOn: $alertsOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ostrzeżenia na desce").font(.subheadline)
                    Text("Gorący silnik, możliwe oblodzenie, nowy kod błędu, mało powietrza w oponie, słaba bateria telefonu.")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            Button("Pokaż przykład na desce", action: testAlert).font(.caption.bold()).buttonStyle(.bordered)

            Divider()

            Toggle(isOn: Binding(get: { fallOn }, set: { fallOn = $0; fall.setEnabled($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Wykrywanie wywrotki").font(.subheadline)
                    Text("Eksperymentalne, wymaga płytki CAN. Po wywrotce masz 30 sekund na „Nic mi nie jest” (także OK na kierownicy), potem telefon wyje i pokazuje miejsce. Sam nie zadzwoni — iOS na to nie pozwala.")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            if fallOn {
                TextField("Numer bliskiej osoby (do SMS-a z miejscem)", text: $contact)
                    .keyboardType(.phonePad).textFieldStyle(.roundedBorder)
            }
            Button("Wypróbuj alarm") { fall.begin() }.font(.caption.bold()).buttonStyle(.bordered).tint(.red)
        }
        .tint(AppStyle.accent)
        .card()
    }
}

struct TyreCard: View {
    @ObservedObject var tyres: TyreSensors

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardHeader(String(localized: "Ciśnienie w oponach"), icon: "exclamationmark.tirepressure", tint: .blue)
            Toggle(isOn: Binding(get: { tyres.isEnabled }, set: { tyres.setEnabled($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Czujniki Bluetooth na wentylach").font(.subheadline)
                    Text("Popularne nakrętki BLE (ZEEPIN / TP630 albo SYTPMS). Nie trzeba ich parować. Jeszcze niesprawdzone z prawdziwym czujnikiem.")
                        .font(.caption2).foregroundColor(.secondary)
                }
            }
            if tyres.isEnabled {
                wheel(.front, String(localized: "Przód"))
                wheel(.rear, String(localized: "Tył"))
                if tyres.seen.isEmpty {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Szukam czujników… Nadają, gdy koło się kręci albo zmienia się ciśnienie.") }
                        .font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .tint(AppStyle.accent)
        .card()
    }

    private func wheel(_ w: TyreSensors.Wheel, _ name: String) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text(name).font(.subheadline.bold())
                Spacer()
                if let s = tyres.latest[w] {
                    Text(verbatim: String(format: "%.2f bar · %.0f°C", s.reading.bar, s.reading.tempC)).font(.subheadline.monospacedDigit())
                        .foregroundColor(s.reading.bar < (tyres.limits[w] ?? 0) ? .red : .primary)
                }
                Menu(tyres.assigned[w] == nil ? String(localized: "Wybierz czujnik") : String(localized: "Zmień")) {
                    ForEach(tyres.seen) { s in
                        Button { tyres.assign(s.id, to: w) } label: { Text(verbatim: "\(s.name) · \(String(format: "%.2f bar", s.reading.bar))") }
                    }
                    if tyres.assigned[w] != nil { Button("Odłącz", role: .destructive) { tyres.assign(nil, to: w) } }
                }
                .font(.caption.bold())
            }
            Stepper(value: Binding(get: { tyres.limits[w] ?? 2 }, set: { tyres.limits[w] = $0 }), in: 1.2...3.5, step: 0.1) {
                Text(String(format: String(localized: "Ostrzegaj poniżej %.1f bar"), tyres.limits[w] ?? 2)).font(.caption).foregroundColor(.secondary)
            }
        }
        .padding(10)
        .background(AppStyle.inset, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
