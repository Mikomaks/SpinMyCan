// ContentView+Media.swift
// Spotify and the photo source of the Memories screen.
// (State lives in ContentView.swift; these are its extensions, split by area.)

import SwiftUI

extension ContentView {
    /// What is playing, for the recorder and the CAN log (they have no view to ask).
    static weak var nowPlayingRef: NowPlayingManager?
    static weak var spotifyRef: SpotifyWebManager?

    // MARK: — Wspomnienia (wybór źródła zdjęć)

    var memoriesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardHeader(String(localized: "Wspomnienia — źródło zdjęć"), icon: "photo.stack")

            // UWAGA: NIE używamy Picker(.menu) — podgląd dashboardu odświeża się co 1s
            // (dashboardImage to @State), więc całe body się przebudowuje i wyskakujące
            // menu jest natychmiast zamykane („pulsuje", nie da się przewinąć).
            // Arkusz z listą przeżywa przebudowę rodzica i lepiej znosi długie listy.
            Button {
                loadMemoryAlbums(force: true)
                showAlbumPicker = true
            } label: {
                HStack {
                    Text(currentMemorySourceName)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption).foregroundColor(.secondary)
                }
                .padding(.vertical, 8).padding(.horizontal, 10)
                .background(Color(.systemBackground))
                .cornerRadius(8)
            }

            Text(memoriesAlbumID.isEmpty
                 ? String(localized: "Miks: zdjęcia z tego dnia w poprzednich latach, ulubione ❤️ i losowe z biblioteki. Uwaga: losowe obejmują też zrzuty ekranu.")
                 : String(localized: "Tylko wybrany album. Zdjęcia grupowane po dniach, po 1-3 obok siebie."))
                .font(.caption).foregroundColor(.secondary)

            if memoryAlbums.isEmpty {
                Text("(nie znalazłem albumów — sprawdź dostęp do Zdjęć)")
                    .font(.caption2).foregroundColor(.orange)
            }
        }
        .card()
        .onAppear { loadMemoryAlbums() }
        .fullScreenCover(isPresented: $showAlbumPicker) { albumPickerSheet }
    }

    /// Nazwa aktualnie wybranego źródła (do przycisku).
    var currentMemorySourceName: String {
        if memoriesAlbumID.isEmpty { return String(localized: "Wszystkie (tego dnia + ulubione + losowe)") }
        if memoriesAlbumID == MemoriesManager.favoritesID {
            return favoritesCount > 0 ? String(localized: "Ulubione · \(favoritesCount) zdjęć") : String(localized: "Ulubione")
        }
        if let a = memoryAlbums.first(where: { $0.id == memoriesAlbumID }) {
            return String(localized: "\(a.title) · \(a.count) zdjęć")
        }
        return String(localized: "Wybrany album")
    }

    /// Lista źródeł w arkuszu — odporna na 1Hz przebudowę widoku pod spodem.
    var albumPickerSheet: some View {
        NavigationView {
            List {
                Section {
                    albumRow(id: "", title: String(localized: "Wszystkie"), subtitle: String(localized: "tego dnia + ulubione + losowe"))
                    albumRow(id: MemoriesManager.favoritesID, title: String(localized: "Ulubione"),
                             subtitle: favoritesCount > 0 ? String(localized: "\(favoritesCount) zdjęć z serduszkiem")
                                                          : String(localized: "zdjęcia oznaczone serduszkiem"))
                }
                Section("Twoje albumy") {
                    if memoryAlbums.isEmpty {
                        Text("Brak albumów (albo jeszcze się ładują)")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    ForEach(memoryAlbums) { a in
                        albumRow(id: a.id, title: a.title, subtitle: String(localized: "\(a.count) zdjęć"))
                    }
                }
            }
            .navigationTitle("Źródło zdjęć")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    BackButton { showAlbumPicker = false }
                }
            }
        }
    }

    func albumRow(id: String, title: String, subtitle: String) -> some View {
        Button {
            memoriesAlbumID = id
            memories.stop(); memories.start()   // przebuduj kadry na nowym źródle
            showAlbumPicker = false
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundColor(.primary)
                    Text(subtitle).font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if memoriesAlbumID == id {
                    Image(systemName: "checkmark").foregroundColor(.accentColor)
                }
            }
        }
    }

    /// Wczytuje listę albumów w tle (fetch PhotoKit potrafi chwilę potrwać).
    func loadMemoryAlbums(force: Bool = false) {
        guard force || memoryAlbums.isEmpty else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let list = MemoriesManager.availableAlbums()
            let favs = MemoriesManager.favoritesCount()
            DispatchQueue.main.async { memoryAlbums = list; favoritesCount = favs }
        }
    }

    // MARK: — Spotify Card

    var spotifyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                CardHeader("Spotify", icon: "music.note", tint: .green)
                Spacer()
                // Wskaźnik stanu
                HStack(spacing: 5) {
                    Circle()
                        .fill(spotify.isConnected ? Color.green : Color.gray.opacity(0.4))
                        .frame(width: 8, height: 8)
                    Text(spotify.statusText)
                        .font(.caption)
                        .foregroundColor(spotify.isConnected ? .green : .secondary)
                        .lineLimit(1)
                }
            }

            if !spotify.isConnected {
                // ── Instrukcja i Client ID ──
                VStack(alignment: .leading, spacing: 6) {
                    Text("Wymaga bezpłatnego Spotify Developer Account:")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("1. developer.spotify.com → utwórz app\n2. Redirect URI: wassup-myspin://spotify-callback\n3. Wklej Client ID poniżej")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(6)
                        .background(AppStyle.inset)
                        .cornerRadius(6)

                    HStack(spacing: 8) {
                        TextField("Client ID (32 znaki hex)", text: $spotifyClientID)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(.caption, design: .monospaced))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onChange(of: spotifyClientID) {
                                spotify.clientID = spotifyClientID
                            }

                        Button {
                            spotify.clientID = spotifyClientID
                            spotify.authenticate()
                        } label: {
                            Text("Połącz")
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .disabled(spotifyClientID.count < 20)
                    }
                }
            } else {
                // ── Połączony: pokaż co gra ──
                HStack(spacing: 10) {
                    if let art = spotify.artwork {
                        Image(uiImage: art)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 40, height: 40)
                            .cornerRadius(4)
                            .clipped()
                    } else {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(.systemGray5))
                            .frame(width: 40, height: 40)
                            .overlay(Image(systemName: "music.note").foregroundColor(.secondary))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        if spotify.title.isEmpty {
                            Text("Nic nie gra").font(.caption).foregroundColor(.secondary)
                        } else {
                            Text(spotify.title)
                                .font(.caption.bold())
                                .lineLimit(1)
                            Text(spotify.artist)
                                .font(.system(size: 10))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    Button {
                        spotify.disconnect()
                        spotifyClientID = spotify.clientID
                    } label: {
                        Text("Rozłącz")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }
                // Notice o nowych uprawnieniach (sterowanie joystickiem wymaga modify scope)
                if spotify.statusText.contains("modify") {
                    Text("💡 Rozłącz i połącz ponownie — potrzebne nowe uprawnienie do sterowania odtwarzaniem")
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            // Skąd deska bierze „co gra": system (MR) albo Spotify (SP)
            Group {
                if !nowPlaying.title.isEmpty {
                    Text("🎵 MR: \(nowPlaying.title) — \(nowPlaying.artist)")
                        .foregroundColor(.green)
                } else if !spotify.title.isEmpty {
                    Text("🎵 SP: \(spotify.title) — \(spotify.artist)")
                        .foregroundColor(.cyan)
                } else {
                    Text("🎵 \(nowPlaying.debugInfo)")
                        .foregroundColor(.orange)
                }
            }
            .font(.system(size: 10, design: .monospaced))
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .card()
    }

    static func playingTrack() -> (title: String, artist: String)? {
        if let np = nowPlayingRef, !np.title.isEmpty { return np.isPlaying ? (np.title, np.artist) : nil }
        if let sp = spotifyRef, !sp.title.isEmpty, sp.isPlaying { return (sp.title, sp.artist) }
        return nil
    }

    static func playingTrackLabel() -> String? {
        playingTrack().map { $0.artist.isEmpty ? $0.title : "\($0.artist) — \($0.title)" }
    }

}
