// DashAlerts.swift
// Warnings on the dash: engine too hot, ice, a new trouble code, low tyre pressure, phone
// battery. Each one comes up once, and again only after it has gone away and come back.

import Foundation
import UIKit

struct DashAlerts {
    enum Kind: String, CaseIterable { case coolant, ice, code, tyre, battery }

    struct Input {
        var coolantC: Double?
        var airC: Double?
        var speedKmh = 0.0
        var engineRunning = false
        var codes: StoredCodes?             // from frame 0x441; nil = not seen
        var tyres: TyreSnapshot?
        var phoneBattery: Double?           // 0…1; nil = unknown
        var phoneCharging = false
    }

    /// ANCS-like categories of our own, so the banner can pick the icon and colour (DashOverlayPaint).
    static func category(_ k: Kind) -> UInt8 { [.coolant: 200, .ice: 201, .code: 202, .tyre: 203, .battery: 204][k]! }

    private var active: Set<String> = []
    private var knownCodes: Set<String>?    // codes already there when we first looked are not news
    private var serial: UInt32 = 0

    /// Call about once a second; returns the warnings that have just begun.
    mutating func update(_ i: Input) -> [DashNotification] {
        var out: [DashNotification] = []
        func note(_ k: Kind, _ title: String, _ text: String) {
            serial += 1
            out.append(DashNotification(uid: 0xE000_0000 + serial, category: Self.category(k), appId: "alert.\(k.rawValue)",
                                        appName: String(localized: "Ostrzeżenie"), title: title, message: text))
        }
        /// `on` starts the warning, `off` ends it; in between nothing changes (no flapping at the limit).
        func edge(_ key: String, on: Bool, off: Bool) -> Bool {
            if on, !active.contains(key) { active.insert(key); return true }
            if off { active.remove(key) }
            return false
        }

        if let c = i.coolantC, edge("coolant", on: c >= FrameRenderer.coolantHotC, off: c < FrameRenderer.coolantHotC - 7) {
            note(.coolant, String(localized: "Silnik się przegrzewa: \(Int(c.rounded()))°C"),
                 String(localized: "Zjedź i daj mu ostygnąć. Nie odkręcaj korka chłodnicy, dopóki jest gorący."))
        }
        // The road can be icy a little above zero; only worth saying when riding.
        if let a = i.airC, edge("ice", on: a <= 3 && i.speedKmh > 10, off: a >= 6) {
            note(.ice, String(localized: "Możliwe oblodzenie: \(Int(a.rounded()))°C"),
                 String(localized: "Uważaj na mostach, w lesie i w cieniu — tam lód trzyma się najdłużej."))
        }
        if let c = i.codes, c.complete {
            let now = Set(c.codes)
            if let known = knownCodes {
                for code in c.codes where !known.contains(code) {
                    note(.code, String(localized: "Nowy kod błędu: \(code)"), Obd.meaning(code) ?? String(localized: "Szczegóły w apce: Mostek CAN → Kody błędów."))
                }
            }
            knownCodes = now
        }
        for (key, wheel, name) in [("tyreF", i.tyres?.front, String(localized: "przód")), ("tyreR", i.tyres?.rear, String(localized: "tył"))] {
            guard let w = wheel, !w.isStale else { continue }
            if edge(key, on: w.isLow, off: !w.isLow) {
                note(.tyre, String(format: String(localized: "Mało powietrza, %@: %.1f bar"), name, w.bar), String(localized: "Zwolnij i sprawdź oponę przy najbliższej okazji."))
            }
        }
        if let b = i.phoneBattery, edge("battery", on: b <= 0.15 && !i.phoneCharging, off: b > 0.25 || i.phoneCharging) {
            note(.battery, String(localized: "Telefon: \(Int((b * 100).rounded()))% baterii"), String(localized: "Gdy padnie, zniknie deska i nawigacja. Podłącz ładowanie."))
        }
        return out
    }
}
