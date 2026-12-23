// FallAlarm.swift
// After a fall (FallDetector): 30 seconds to say "I'm fine" — on the phone or with OK on the
// handlebar — then a siren and a screen with the location for whoever comes to help.
// iOS lets no app call or send a message by itself; the buttons only prepare it.

import SwiftUI
import AVFoundation
import MapKit
import UserNotifications
import Combine

final class FallAlarm: ObservableObject {
    /// Id of the banner on the dash; nothing the phone ever uses.
    static let bannerID: UInt32 = 0xEFFF_0001

    @Published private(set) var countdown: FallCountdown?
    @Published private(set) var phase: FallCountdown.Phase = .cancelled
    @Published private(set) var place: CLLocationCoordinate2D?
    @Published private(set) var address = ""

    /// Lean from the motorcycle's own sensor (needs the CAN board) — the phone's is not trusted here:
    /// it falls out of the mount, gets taken out at a stop…
    var lean: () -> Double? = { nil }
    var speedKmh: () -> Double = { 0 }
    var location: () -> CLLocationCoordinate2D? = { nil }
    weak var overlay: DashOverlay?

    private var detector = FallDetector()
    private var timer: DispatchSourceTimer?
    private var player: AVAudioPlayer?

    var isEnabled: Bool { UserDefaults.standard.bool(forKey: "fallAlarm") }

    func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "fallAlarm")
        on ? start() : stop()
    }

    func start() {
        guard isEnabled, timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: .main)
        t.schedule(deadline: .now() + 1, repeating: 0.25, leeway: .milliseconds(50))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func stop() { timer?.cancel(); timer = nil; if countdown != nil { cancel() } }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime, v = speedKmh()
        if var c = countdown {
            c.feed(speedKmh: v, lean: lean() ?? 0, at: now)
            countdown = c
            show(c.phase(at: now))
        } else if let l = lean(), detector.feed(lean: l, speedKmh: v, at: now) {
            begin()
        }
    }

    /// Also the "try it" button in the settings.
    func begin() {
        guard countdown == nil else { return }
        if timer == nil {                       // trying it out with the feature off
            let t = DispatchSource.makeTimerSource(queue: .main)
            t.schedule(deadline: .now(), repeating: 0.25)
            t.setEventHandler { [weak self] in self?.tick() }
            t.resume(); timer = t
        }
        countdown = FallCountdown(startedAt: ProcessInfo.processInfo.systemUptime)
        place = location(); address = ""
        overlay?.post(DashNotification(uid: Self.bannerID, category: DashNotification.fallCategory, appId: "fall", appName: "SpinMyCan",
                                       title: String(localized: "Wywrotka? Naciśnij OK, jeśli nic Ci nie jest"), canAccept: true),
                      at: ProcessInfo.processInfo.systemUptime, force: true)
        let n = UNMutableNotificationContent()
        n.title = String(localized: "Wykryto wywrotkę")
        n.body = String(localized: "Za 30 sekund włączy się alarm. Otwórz apkę, żeby go odwołać.")
        n.sound = .default; n.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "fall", content: n, trigger: nil))
        if let p = place {
            Task { @MainActor in
                guard let r = MKReverseGeocodingRequest(location: CLLocation(latitude: p.latitude, longitude: p.longitude)),
                      let item = try? await r.mapItems.first else { return }
                address = item.address?.fullAddress ?? item.name ?? ""
            }
        }
        show(.counting(Int(FallCountdown.seconds)))
    }

    func cancel() { countdown?.cancel(); show(.cancelled) }

    private func show(_ p: FallCountdown.Phase) {
        guard p != phase || p == .alarm else { return }
        let old = phase
        phase = p
        switch p {
        case .counting(let n): if n <= 10 || n % 5 == 0 { play(Self.beep) }
        case .alarm: if old != .alarm || player?.isPlaying != true { play(Self.siren, loop: true) }
        case .cancelled:
            countdown = nil
            player?.stop(); player = nil
            overlay?.remove(uid: Self.bannerID, at: ProcessInfo.processInfo.systemUptime)
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["fall"])
            if !isEnabled { timer?.cancel(); timer = nil }
        }
    }

    // MARK: Sound

    private func play(_ wav: Data, loop: Bool = false) {
        // .playback sounds with the mute switch on and the screen locked.
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        player = try? AVAudioPlayer(data: wav)
        player?.numberOfLoops = loop ? -1 : 0
        player?.volume = 1
        player?.play()
    }

    private static let beep = wav(seconds: 0.18) { _ in 1400 }
    /// Up and down between 700 and 1600 Hz, twice a second.
    private static let siren = wav(seconds: 2) { t in 1150 + 450 * sin(2 * .pi * 2 * t) }

    /// 16-bit mono WAV of a tone with a changing pitch.
    static func wav(seconds: Double, pitch: (Double) -> Double) -> Data {
        let rate = 22_050, n = Int(seconds * Double(rate))
        var phase = 0.0, pcm = Data(capacity: n * 2)
        for i in 0..<n {
            phase += 2 * .pi * pitch(Double(i) / Double(rate)) / Double(rate)
            let edge = min(1, Double(min(i, n - i)) / 200)                      // no click at the ends
            withUnsafeBytes(of: Int16(max(-1, min(1, sin(phase) * 1.6)) * 30_000 * edge).littleEndian) { pcm.append(contentsOf: $0) }
        }
        var d = Data()
        func le<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(Data("RIFF".utf8)); le(UInt32(36 + pcm.count)); d.append(Data("WAVEfmt ".utf8)); le(UInt32(16)); le(UInt16(1)); le(UInt16(1))
        le(UInt32(rate)); le(UInt32(rate * 2)); le(UInt16(2)); le(UInt16(16)); d.append(Data("data".utf8)); le(UInt32(pcm.count))
        return d + pcm
    }
}

struct FallAlarmView: View {
    @ObservedObject var alarm: FallAlarm
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            (alarm.phase == .alarm ? Color.red : Color(red: 0.55, green: 0.05, blue: 0.05)).ignoresSafeArea()
            VStack(spacing: 20) {
                if case .counting(let n) = alarm.phase {
                    Text("Wykryto wywrotkę").font(.title.bold())
                    Text(verbatim: "\(n)").font(.system(size: 150, weight: .black, design: .rounded)).contentTransition(.numericText())
                    Text("Za chwilę włączy się głośny alarm i lokalizacja dla osoby, która przyjdzie z pomocą.")
                        .multilineTextAlignment(.center).opacity(0.85)
                } else {
                    Label("Wypadek motocyklisty", systemImage: "cross.case.fill").font(.title.bold())
                    Text("Zadzwoń pod 112 i podaj to miejsce:").font(.headline)
                    if let p = alarm.place {
                        Map(initialPosition: .camera(MapCamera(centerCoordinate: p, distance: 1500))) { Marker("", coordinate: p) }
                            .frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 16))
                        if !alarm.address.isEmpty { Text(verbatim: alarm.address).font(.title3.bold()).multilineTextAlignment(.center) }
                        Text(verbatim: String(format: "%.5f, %.5f", p.latitude, p.longitude)).font(.title3.monospacedDigit())
                    } else { Text("Brak pozycji GPS").font(.title3) }
                    Button { openURL(URL(string: "tel://112")!) } label: {
                        Label("Zadzwoń 112", systemImage: "phone.fill").font(.title2.bold()).frame(maxWidth: .infinity).padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent).tint(.white).foregroundColor(.red)
                    if let sms { Button { openURL(sms) } label: { Label("Wyślij miejsce bliskiej osobie", systemImage: "message.fill").font(.headline) } }
                }
                Spacer(minLength: 0)
                Button { alarm.cancel() } label: {
                    Text("Nic mi nie jest").font(.system(size: 34, weight: .black, design: .rounded))
                        .frame(maxWidth: .infinity).frame(height: alarm.phase == .alarm ? 80 : 150)
                        .background(.white, in: RoundedRectangle(cornerRadius: 28)).foregroundColor(.black)
                }
                .buttonStyle(.plain)
            }
            .padding(24).foregroundColor(.white)
        }
        .interactiveDismissDisabled()
    }

    private var sms: URL? {
        let to = (UserDefaults.standard.string(forKey: "fallContact") ?? "").filter { $0.isNumber || $0 == "+" }
        guard !to.isEmpty, let p = alarm.place else { return nil }
        let text = String(localized: "Miałem wywrotkę na motocyklu. Jestem tutaj:") + " https://maps.apple.com/?ll=\(p.latitude),\(p.longitude)"
        return text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).flatMap { URL(string: "sms:\(to)&body=\($0)") }
    }
}
