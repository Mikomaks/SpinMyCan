// ConnectionStats.swift
// Counters for the link log: frames sent to the dash and Wi-Fi changes.

import Foundation
import Network

/// Sekundowe podsumowanie wysyłki klatek na wyświetlacz (do dziennika łącza).
/// Dotykane tylko z wątku głównego (wywołanie zwrotne RTT i takt 1 Hz).
final class FrameStats {
    private var sum = 0.0, maxRtt = 0.0, n = 0
    private var lastSent = 0, lastDropped = 0

    func add(_ rtt: TimeInterval) {
        sum += rtt; n += 1; maxRtt = max(maxRtt, rtt)
    }

    func take(sent: Int, dropped: Int) -> (sent: Int, dropped: Int, rttAvg: Double, rttMax: Double) {
        defer { sum = 0; n = 0; maxRtt = 0; lastSent = sent; lastDropped = dropped }
        return (max(0, sent - lastSent), max(0, dropped - lastDropped), n > 0 ? sum / Double(n) : 0, maxRtt)
    }
}

/// Pilnuje, czy telefon ma w ogóle połączenie WiFi (z czymkolwiek), i zgłasza zmiany.
/// Sam stan sieci, bez nazwy — do odróżnienia „iPhone zgubił WiFi motocykla" od
/// „WiFi było, a padło tylko połączenie z deską".
final class WifiWatch {
    private var monitor: NWPathMonitor?
    private var last: NWPath.Status?

    func start(_ report: @escaping (String) -> Void) {
        guard monitor == nil else { return }
        let m = NWPathMonitor(requiredInterfaceType: .wifi)
        m.pathUpdateHandler = { [weak self] path in
            guard let self, path.status != self.last else { return }
            self.last = path.status
            report(path.status == .satisfied ? "WiFi telefonu: połączone" : "WiFi telefonu: BRAK połączenia (\(path.status))")
        }
        m.start(queue: DispatchQueue(label: "wifiwatch"))
        monitor = m
    }
}
