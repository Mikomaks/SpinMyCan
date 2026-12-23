// SafetyCards.swift
// Settings: warnings on the dash, fall detection.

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
                    Text("Gorący silnik, możliwe oblodzenie, nowy kod błędu, słaba bateria telefonu.")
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
