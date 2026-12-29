// What Now Playing can do besides play and pause: the songs you played before, a timer that stops the music,
// and a link to the song. The songs stay on this Mac. Browsers are left out, so nothing you watch is written down.

import AppKit
import CryptoKit
import Observation
import SwiftUI

struct PlayedSong: Codable, Equatable, Identifiable {
    var title: String
    var artist: String
    /// The app's bundle ID.
    var app: String
    /// Spotify's own address for the song: "spotify:track:…".
    var uri: String?
    var id: String { app + "|" + title + "|" + artist }
    /// The name of its little cover.
    var file: String { SHA256.hash(data: Data(id.utf8)).prefix(10).map { String(format: "%02x", $0) }.joined() + ".jpg" }

    /// Only a real address goes any further, because it ends up in a command.
    static func checked(_ uri: String?) -> String? {
        guard let uri, uri.range(of: "^spotify:(track|episode):[A-Za-z0-9]{22}$", options: .regularExpression) != nil else { return nil }
        return uri
    }
    static func webLink(_ uri: String?) -> URL? {
        guard let parts = checked(uri)?.split(separator: ":"), parts.count == 3 else { return nil }
        return URL(string: "https://open.spotify.com/\(parts[1])/\(parts[2])")
    }
    /// What the copy button copies: the link, or the words when there is none.
    static func words(_ title: String, _ artist: String, uri: String?) -> String {
        webLink(uri)?.absoluteString ?? [title, artist].filter { !$0.isEmpty }.joined(separator: " by ")
    }

    /// Newest first, each song once.
    static func adding(_ song: PlayedSong, to all: [PlayedSong], most: Int = 24) -> [PlayedSong] {
        Array(([song] + all.filter { $0.id != song.id }).prefix(most))
    }
}

@MainActor @Observable
final class PlayedModel {
    static let shared = PlayedModel()
    /// A song counts once it has played this long, so skipping through a list leaves nothing.
    static let least: TimeInterval = 20

    private(set) var songs: [PlayedSong] = P.defaults.data(forKey: "playedSongs").flatMap { try? JSONDecoder().decode([PlayedSong].self, from: $0) } ?? []
    @ObservationIgnored private var covers: [String: NSImage] = [:]

    private static var folder: URL { P.support("Played") }
    static var remembers: Bool { P.bool("rememberSongs", true) }

    /// The songs before this one.
    var before: [PlayedSong] {
        let media = MediaModel.shared
        // Someone may be looking at your screen.
        guard !Activities.shared.privacy else { return [] }
        return songs.filter { !(media.active && $0.title == media.title && $0.artist == media.artist) }
    }

    /// A new song started.
    func began(_ key: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.least) {
            MainActor.assumeIsolated {
                guard MediaModel.shared.trackKey == key else { return }
                PlayedModel.shared.keep(MediaModel.shared)
            }
        }
    }

    func keep(_ media: MediaModel) {
        guard Self.remembers, media.playing, !media.isBrowser, !media.bundleID.isEmpty, !media.title.isEmpty, !Activities.shared.privacy else { return }
        let song = PlayedSong(title: media.title, artist: media.artist, app: media.bundleID, uri: uri(for: media))
        let old = songs
        songs = PlayedSong.adding(song, to: old)
        P.set(try? JSONEncoder().encode(songs), "playedSongs")
        for gone in old where !songs.contains(where: { $0.id == gone.id }) { drop(gone) }
        if let art = media.artwork, !media.artworkIsIcon, let data = Self.small(art) {
            try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? data.write(to: Self.folder.appendingPathComponent(song.file), options: .atomic)
            covers[song.id] = NSImage(data: data)
        }
    }

    /// Spotify says the address of each song it starts.
    func uri(for media: MediaModel) -> String? {
        guard let track = SecondPlayer.shared.tracks[media.bundleID], track.title == media.title else { return nil }
        return PlayedSong.checked(track.uri)
    }

    func cover(_ song: PlayedSong) -> NSImage? {
        if let known = covers[song.id] { return known }
        guard let image = NSImage(contentsOf: Self.folder.appendingPathComponent(song.file)) else { return nil }
        covers[song.id] = image
        return image
    }

    func forget() {
        songs = []; covers = [:]
        P.set(nil, "playedSongs")
        try? FileManager.default.removeItem(at: Self.folder)
    }
    private func drop(_ song: PlayedSong) {
        covers[song.id] = nil
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(song.file))
    }

    private static func small(_ image: NSImage) -> Data? {
        let side = 104
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0), image.size.width > 0, image.size.height > 0 else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let scale = max(CGFloat(side) / image.size.width, CGFloat(side) / image.size.height)
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: NSRect(x: (CGFloat(side) - size.width) / 2, y: (CGFloat(side) - size.height) / 2, width: size.width, height: size.height))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    /// Spotify plays the exact song. The other apps get opened on a search, or just opened.
    func play(_ song: PlayedSong) {
        if let uri = PlayedSong.checked(song.uri) {
            SecondPlayer.shared.play(uri)
        } else if let url = Self.search(song) {
            NSWorkspace.shared.open(url)
        } else if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: song.app) {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    static func search(_ song: PlayedSong) -> URL? {
        let words = song.title + " " + song.artist
        switch song.app {
        case "com.spotify.client":
            return words.addingPercentEncoding(withAllowedCharacters: .alphanumerics).flatMap { URL(string: "spotify:search:" + $0) }
        case "com.apple.Music":
            var parts = URLComponents(string: "https://music.apple.com/search")
            parts?.queryItems = [URLQueryItem(name: "term", value: words)]
            return parts?.url
        default: return nil
        }
    }
}

/// Pauses what's playing after a while, or when the song ends.
@MainActor @Observable
final class SleepTimer {
    static let shared = SleepTimer()
    enum End: Equatable { case at(Date), song(String) }
    private(set) var end: End?

    func set(minutes: Int) { end = .at(Date().addingTimeInterval(Double(minutes) * 60)) }
    func setSong() { end = .song(MediaModel.shared.trackKey) }
    func cancel() { end = nil }

    /// Whether it's time, with a second to spare so the next song doesn't start.
    static func isOver(_ end: End, now: Date, track: String, left: Double?) -> Bool {
        switch end {
        case .at(let date): return now >= date
        case .song(let key): return key != track || (left.map { $0 < 1.2 } ?? false)
        }
    }

    func tick() {
        guard let end else { return }
        let media = MediaModel.shared, now = Date()
        guard Self.isOver(end, now: now, track: media.trackKey, left: media.duration > 0 ? media.duration - media.elapsed(at: now) : nil) else { return }
        self.end = nil
        if media.playing { MediaEngine.shared.pause() }
    }

    func line(now: Date) -> String? {
        switch end {
        case nil: return nil
        case .song: return "Stops after this"
        case .at(let date): return "Stops in \(max(1, Int((date.timeIntervalSince(now) / 60).rounded(.up)))) min"
        }
    }
}
