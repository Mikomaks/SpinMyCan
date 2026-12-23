// TyreSensors.swift
// Tyre pressure from cheap Bluetooth valve caps. They cannot be connected to: they shout their
// readings in advertisements, so the app only listens. Two common families are understood
// (formats as published by github.com/ra6070/BLE-TPMS and github.com/andi38/TPMS):
//   A — ZEEPIN / TP630 / "TPMS1_…": 18 bytes, service FBB0
//       company 00 01 · wheel 80… · EA CA · address ×3 · pressure Pa (LE32) · temperature 0.01 °C (LE32) · battery % · alarm
//   B — SYTPMS, name "BR": 7 bytes, service 27A5
//       status · battery 0.1 V · temperature °C · absolute pressure 0.1 psi (BE16) · checksum
// Not tried with real sensors yet.

import Foundation
import CoreBluetooth
import Combine

struct TyreReading: Equatable {
    var bar: Double                 // above atmospheric, as on a gauge
    var tempC: Double
    var battery: Double             // 0…1

    static func parse(_ d: Data, name: String?) -> TyreReading? {
        let b = [UInt8](d)
        if b.count == 18, b[0] == 0x00, b[1] == 0x01, b[3] == 0xEA, b[4] == 0xCA {
            func le(_ i: Int) -> Int32 { Int32(bitPattern: UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24) }
            let r = TyreReading(bar: Double(le(8)) / 100_000, tempC: Double(le(12)) / 100, battery: Double(min(100, b[16])) / 100)
            return r.isSane ? r : nil
        }
        if b.count == 7, name == nil || name == "BR" {
            let abs = Double(UInt16(b[3]) << 8 | UInt16(b[4])) / 10 * 0.0689476
            // 3 V when new, about 2.2 V when finished.
            let r = TyreReading(bar: max(0, abs - 1.01325), tempC: Double(Int8(bitPattern: b[2])), battery: max(0, min(1, (Double(b[1]) / 10 - 2.2) / 0.8)))
            return r.isSane && (15...40).contains(b[1]) ? r : nil
        }
        return nil
    }
    private var isSane: Bool { (0...8).contains(bar) && (-40...120).contains(tempC) }
}

/// What the dash shows; nil wheel = no sensor assigned or nothing heard yet.
struct TyreSnapshot: Equatable {
    struct Wheel: Equatable { var bar: Double; var tempC: Double; var isLow: Bool; var isStale: Bool }
    var front: Wheel?
    var rear: Wheel?
}

final class TyreSensors: NSObject, ObservableObject {
    enum Wheel: String, CaseIterable { case front, rear }
    struct Seen: Identifiable, Equatable { var id: UUID; var name: String; var reading: TyreReading; var at: Date }

    @Published private(set) var seen: [Seen] = []
    @Published private(set) var assigned: [Wheel: UUID] = [:]
    @Published private(set) var latest: [Wheel: Seen] = [:]
    /// Below this (bar) a wheel turns red and a warning comes up. Suzuki's cold figures are 2.5 / 2.9.
    @Published var limits: [Wheel: Double] { didSet { save() } }

    static let services = [CBUUID(string: "FBB0"), CBUUID(string: "27A5")]
    static let staleAfter: TimeInterval = 15 * 60       // standing still they report only every few minutes

    private let d: UserDefaults
    private var central: CBCentralManager?
    private var rescan: Timer?
    private let lock = NSLock()
    private var shared: TyreSnapshot?

    init(defaults: UserDefaults = .standard) {
        d = defaults
        limits = [.front: d.object(forKey: "tyre.limit.front") as? Double ?? 2.1, .rear: d.object(forKey: "tyre.limit.rear") as? Double ?? 2.4]
        super.init()
        for w in Wheel.allCases { assigned[w] = d.string(forKey: "tyre.\(w.rawValue)").flatMap(UUID.init) }
    }

    var isEnabled: Bool { d.bool(forKey: "tyres") }

    func setEnabled(_ on: Bool) {
        d.set(on, forKey: "tyres")
        on ? start() : stop()
        objectWillChange.send()
    }

    func start() {
        guard isEnabled, central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        // In the background iOS reports each sensor once per scan — start a new scan now and then.
        rescan = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.scan() }
    }

    func stop() {
        rescan?.invalidate(); rescan = nil
        central?.stopScan(); central = nil
        seen = []; latest = [:]
        publish()
    }

    private func scan() {
        guard let c = central, c.state == .poweredOn else { return }
        c.stopScan()
        c.scanForPeripherals(withServices: Self.services, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        publish()                       // readings age even when nothing new comes
    }

    func assign(_ id: UUID?, to w: Wheel) {
        if let id, let other = Wheel.allCases.first(where: { $0 != w && assigned[$0] == id }) { assigned[other] = nil; latest[other] = nil; save() }
        assigned[w] = id
        latest[w] = seen.first { $0.id == id }
        save(); publish()
    }

    private func save() {
        for w in Wheel.allCases {
            d.set(assigned[w]?.uuidString, forKey: "tyre.\(w.rawValue)")
            d.set(limits[w], forKey: "tyre.limit.\(w.rawValue)")
        }
    }

    func heard(_ id: UUID, name: String, _ r: TyreReading, at: Date = Date()) {
        let s = Seen(id: id, name: name, reading: r, at: at)
        if let i = seen.firstIndex(where: { $0.id == id }) { seen[i] = s } else { seen.append(s) }
        for w in Wheel.allCases where assigned[w] == id { latest[w] = s }
        publish()
    }

    private func publish(now: Date = Date()) {
        func wheel(_ w: Wheel) -> TyreSnapshot.Wheel? {
            latest[w].map { TyreSnapshot.Wheel(bar: $0.reading.bar, tempC: $0.reading.tempC, isLow: $0.reading.bar < (limits[w] ?? 0),
                                               isStale: now.timeIntervalSince($0.at) > Self.staleAfter) }
        }
        let s = assigned.isEmpty ? nil : TyreSnapshot(front: wheel(.front), rear: wheel(.rear))
        lock.lock(); shared = s; lock.unlock()
    }

    /// For the renderer (any thread).
    func snapshot() -> TyreSnapshot? { lock.lock(); defer { lock.unlock() }; return shared }
}

extension TyreSensors: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) { if c.state == .poweredOn { scan() } }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData a: [String: Any], rssi: NSNumber) {
        let name = a[CBAdvertisementDataLocalNameKey] as? String ?? p.name
        guard let data = a[CBAdvertisementDataManufacturerDataKey] as? Data, let r = TyreReading.parse(data, name: name) else { return }
        heard(p.identifier, name: name ?? "TPMS", r)
    }
}
