// WidgetData.swift
// What the home-screen widget shows, handed over by the app through the App Group.
// The same file is in SpinMyCan/ and in ride_widget/ (tools/imports_check.py compares them).

import Foundation

struct WidgetData: Codable, Equatable {
    struct Ride: Codable, Equatable {
        var id: UUID
        var title: String
        var date: Date
        var km: Double
        var minutes: Int
        var maxLean: Int
    }

    static let kind = "SpinMyCanHome"

    var odometerKm: Int?
    var seasonKm = 0
    var seasonRides = 0
    var ride: Ride?

    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.mikomaks.spinmycan") }
    static func mapURL(dark: Bool, in folder: URL? = folder) -> URL? { folder?.appendingPathComponent(dark ? "last_ride_dark.jpg" : "last_ride_light.jpg") }

    static func load(from folder: URL? = folder) -> WidgetData? {
        folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent("widget.json")) }.flatMap { try? JSONDecoder().decode(WidgetData.self, from: $0) }
    }

    func save(to folder: URL? = folder) {
        guard let folder else { return }
        try? JSONEncoder().encode(self).write(to: folder.appendingPathComponent("widget.json"), options: .atomic)
    }
}
