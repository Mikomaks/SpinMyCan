// PausedWhileHidden.swift
// Freezes content covered by a sheet, so live data does not re-render what nobody sees.

import SwiftUI

/// Treść, której SwiftUI nie aktualizuje, dopóki `paused` jest prawdą (zasłania ją arkusz).
/// Po odsłonięciu aktualizuje się od razu do bieżącego stanu.
struct PausedWhileHidden<Content: View>: View, Equatable {
    let paused: Bool
    let content: Content

    init(paused: Bool, @ViewBuilder content: () -> Content) {
        self.paused = paused
        self.content = content()
    }

    static func == (a: Self, b: Self) -> Bool { a.paused && b.paused }

    var body: some View { content }
}
