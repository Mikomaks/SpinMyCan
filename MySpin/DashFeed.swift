// DashFeed.swift
// Collects the data for one frame of the dashboard and hands it to the renderer.
// One place for both users: the stream to the motorcycle (background thread, up to 20 times
// a second) and the preview in the app (main thread, once a second). Everything read here is
// either behind a lock or safe to read a moment late.

import Foundation
import CoreGraphics

final class DashFeed {
    private weak var motion: MotionManager?
    private weak var bike: BikeLinkManager?
    private weak var nav: NavManager?
    private weak var map: MapSnapshotManager?
    private weak var weather: WeatherManager?
    private weak var segments: SegmentManager?
    private weak var recorder: SessionRecorder?
    private weak var nowPlaying: NowPlayingManager?
    private weak var spotify: SpotifyWebManager?
    private weak var lyrics: LyricsManager?
    private weak var memories: MemoriesManager?
    private weak var snake: SnakeGame?
    private weak var perf: PerfMeter?
    private weak var video: VideoFrameProvider?
    private var overlay: DashOverlay?
    private weak var tyres: TyreSensors?
    private var layoutData: Data?, layout = CustomLayout.standard

    func connect(motion: MotionManager, bike: BikeLinkManager, nav: NavManager, map: MapSnapshotManager,
                 weather: WeatherManager, segments: SegmentManager, recorder: SessionRecorder,
                 nowPlaying: NowPlayingManager, spotify: SpotifyWebManager, lyrics: LyricsManager,
                 memories: MemoriesManager, snake: SnakeGame, perf: PerfMeter,
                 video: VideoFrameProvider, overlay: DashOverlay, tyres: TyreSensors) {
        self.motion = motion; self.bike = bike; self.nav = nav; self.map = map; self.weather = weather
        self.segments = segments; self.recorder = recorder; self.nowPlaying = nowPlaying
        self.spotify = spotify; self.lyrics = lyrics; self.memories = memories; self.snake = snake
        self.perf = perf; self.video = video; self.overlay = overlay; self.tyres = tyres
    }

    /// The JPEG for the display. Video frames go out as they are, unless a banner or menu covers them.
    func streamFrame(_ r: FrameRenderer) -> Data? {
        guard motion != nil else { return nil }
        if fill(r) == .video, let f = video?.currentFrame() {
            return r.overlay?.isEmpty ?? true ? f : (r.render(over: f) ?? f)
        }
        return r.render()
    }

    /// Puts the current data into the renderer; returns the screen being shown.
    @discardableResult
    func fill(_ r: FrameRenderer) -> DashboardScreen {
        let d = UserDefaults.standard
        let raw = d.integer(forKey: "activeScreen")
        let screen = DashboardScreen(rawValue: raw) ?? .classic
        r.activeScreen = raw
        r.ambientEnabled = d.object(forKey: "ambientBG") as? Bool ?? true
        r.theme = DashTheme(rawValue: d.string(forKey: "dashTheme") ?? "") ?? .red
        if screen == .custom {
            let data = d.data(forKey: CustomLayout.key)             // decoded only when it changes
            if data != layoutData { layoutData = data; layout = CustomLayout.load(d) }
            r.customLayout = layout
        }

        // Banner / quick menu on top of whatever the screen shows.
        let over = overlay?.snapshot(at: ProcessInfo.processInfo.systemUptime) ?? DashOverlay.Snapshot()
        r.overlay = over
        r.quickItems = over.menu == nil ? [] : QuickMenu.items(.current(screen: raw, navigating: nav?.isActive ?? false))
        guard screen != .video, let m = motion else { return screen }

        // Speed from the front wheel once the board gives it and GPS has confirmed the scale.
        r.speedKmh     = bike?.wheelSpeedKmh() ?? m.speedKmh
        r.maxSpeedKmh  = m.maxSpeedKmh
        r.avgSpeedKmh  = m.avgSpeedKmh
        // Lean straight from the board at the moment of drawing — no waiting for the phone's sensor
        // tick; records and g-force from behind the sensor lock, the UI fields are up to 1 s old.
        r.leanAngleDeg = bike?.leanDeg() ?? m.liveLeanDeg
        let records = m.liveMax
        r.maxLeanLeft  = records.left
        r.maxLeanRight = records.right
        r.maxGforce    = records.g
        r.gForce       = m.liveGForce
        r.calibrationCountdown = m.calibrationCountdown
        r.headingDeg   = m.headingDeg
        r.altitudeM    = m.altitudeM
        r.tripDistKm   = m.tripDistKm
        r.gpsAccuracy  = m.gpsAccuracy
        r.sessionSec   = m.sessionSec
        r.sunsetString = m.sunsetString
        r.temperatureC = weather?.temperatureC
        r.recordingActive = recorder?.isRecording ?? false
        r.infoChips    = ContentView.dashChips(segments: segments, weather: weather,
                                               navRemaining: nav?.snapshot()?.remainingM ?? 0,
                                               headingDeg: m.headingDeg)
        r.bike         = bike?.snapshot()
        r.suspTravel   = bike?.suspensionTravel()
        r.tyres        = tyres?.snapshot()
        r.ghost        = segments?.ghostSnapshot()
        r.leanSource   = ContentView.leanSource(enabled: d.object(forKey: "bikeLink") as? Bool ?? true,
                                                fromBike: m.leanFromBike, simulated: r.bike?.simulated == true)
        fillMusic(r)
        fillNavigation(r)

        switch screen {
        case .snake:       r.snakeSnapshot = snake?.snapshot()
        case .performance: r.perfSnapshot = perf?.snapshot()
        case .hacker:
            if let feed = bike?.hackerFeed() { r.hackerLines = feed.lines; r.hackerTable = feed.table }
        case .disco:
            // Lyrics are fetched when the track changes (the manager debounces by track).
            lyrics?.update(title: r.npTitle, artist: r.npArtist, duration: r.npDuration)
            let snap = lyrics?.snapshot()
            r.lyricsLines  = snap?.lines  ?? []
            r.lyricsStatus = snap?.status ?? ""
        case .memories:
            if let ms = memories?.snapshot() {
                r.memCurrent = ms.current; r.memPrevious = ms.previous
                r.memSwitchAt = ms.switchAt; r.memCaption = ms.caption; r.memStatus = ms.status
            }
        default: break
        }
        return screen
    }

    private func fillNavigation(_ r: FrameRenderer) {
        r.mapImage = map?.mapImage
        r.nav = nav?.snapshot()
    }

    /// The system player first; Spotify Web API when the system one says nothing.
    private func fillMusic(_ r: FrameRenderer) {
        if let s = spotify, !s.title.isEmpty, (nowPlaying?.title ?? "").isEmpty {
            r.npTitle = s.title; r.npArtist = s.artist; r.npArtwork = s.artwork
            r.npElapsed = s.currentElapsed; r.npDuration = s.duration; r.npIsPlaying = s.isPlaying
        } else {
            let n = nowPlaying
            r.npTitle = n?.title ?? ""; r.npArtist = n?.artist ?? ""; r.npArtwork = n?.artwork
            r.npElapsed = n?.currentElapsed ?? 0; r.npDuration = n?.duration ?? 0; r.npIsPlaying = n?.isPlaying ?? false
        }
    }
}
