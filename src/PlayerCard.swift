// Now Playing, our version: a bigger cover that colours the card, the controls that fit what's on, a sleep timer,
// a button that copies the song's link, and the songs you played before. Cards.swift still has Veylit's own card.

import AppKit
import SwiftUI

enum PlayerLayout {
    static let strip: CGFloat = 40
    static let gap: CGFloat = 12
    @MainActor static var art: CGFloat { IslandModel.shared.compact ? 56 : 76 }

    @MainActor static var height: CGFloat {
        let played = PlayedModel.shared.before.count
        guard MediaModel.shared.active else { return played == 0 ? 72 : (played == 1 ? 76 : 76 + gap + strip) }
        let compact = IslandModel.shared.compact
        var h = art + gap + 16 + gap + 40
        if SecondPlayer.shared.shown != nil { h += gap + 36 }
        if !compact, played > 0 { h += gap + strip }
        return h
    }
}

struct PlayerCard: View {
    var body: some View {
        let media = MediaModel.shared, played = PlayedModel.shared.before
        if media.active { on(media, played) }
        else if let last = played.first, media.error == nil { off(last, Array(played.dropFirst())) }
        else {
            EmptyCard(symbol: "music.note", title: media.error ?? "Nothing playing",
                      detail: "Play something in Music, Spotify, Podcasts or your browser.",
                      actionTitle: media.error == nil ? nil : "Reconnect", action: { MediaEngine.shared.retry() })
        }
    }

    private func on(_ media: MediaModel, _ played: [PlayedSong]) -> some View {
        VStack(spacing: PlayerLayout.gap) {
            HStack(spacing: 16) {
                Button { media.openApp() } label: {
                    ArtworkView(image: media.artwork, appIcon: media.appIcon, size: PlayerLayout.art, radius: 14, badge: false)
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 5)
                }
                .buttonStyle(HoverLiftStyle())
                .help("Open \(media.appName)")
                VStack(alignment: .leading, spacing: 3) {
                    Text(media.displayTitle).font(.system(size: 17, weight: .bold)).tracking(-0.3).lineLimit(1).truncationMode(.tail).help(media.displayTitle)
                    Text(media.album.isEmpty || media.album == media.title ? media.displayArtist : media.displayArtist + " · " + media.album)
                        .font(.system(size: 13)).foregroundStyle(Ink.secondary).lineLimit(1).truncationMode(.tail)
                    if !IslandModel.shared.compact { SourceLine() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 2) { CopySong(); SleepMenu() }
            }
            .frame(height: PlayerLayout.art)
            ScrubberRow(tint: media.accent).frame(height: 16)
            PlayerControls()
            if let other = SecondPlayer.shared.shown {
                SecondPlayerRow(track: other).transition(.opacity.combined(with: .offset(y: 6)))
            }
            if !IslandModel.shared.compact, !played.isEmpty { PlayedStrip(songs: played) }
        }
        .background { CoverWash() }
    }

    /// Nothing is on: the last song, ready to start again.
    private func off(_ last: PlayedSong, _ others: [PlayedSong]) -> some View {
        VStack(spacing: PlayerLayout.gap) {
            HStack(spacing: 14) {
                ArtworkView(image: PlayedModel.shared.cover(last), size: 60, radius: 13, badge: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last played").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.tertiary)
                    Text(last.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    Text(last.artist).font(.system(size: 13)).foregroundStyle(Ink.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Button { PlayedModel.shared.play(last); haptic() } label: { Image(systemName: "play.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(.black) }
                    .buttonStyle(RoundPlayStyle()).help("Play it again").accessibilityLabel("Play \(last.title) again")
            }
            .frame(height: 76)
            if !others.isEmpty { PlayedStrip(songs: others) }
        }
    }
}

/// The cover's colours, spread softly behind the card.
private struct CoverWash: View {
    var body: some View {
        let media = MediaModel.shared
        if let art = media.artwork, !media.artworkIsIcon {
            GeometryReader { geo in
                Image(nsImage: art).resizable().scaledToFill()
                    .frame(width: geo.size.width + 40, height: geo.size.height + 30).clipped()
                    .blur(radius: 44).saturation(1.3).opacity(media.playing ? 0.34 : 0.2)
                    .mask(LinearGradient(colors: [.clear, .black, .black], startPoint: .top, endPoint: .bottom))
                    .offset(x: -20, y: -4)
            }
            .allowsHitTesting(false).accessibilityHidden(true)
            .animation(.easeOut(duration: 0.4), value: media.playing)
        }
    }
}

/// Which app it comes from, and when the timer stops it.
private struct SourceLine: View {
    var body: some View {
        let media = MediaModel.shared
        HStack(spacing: 6) {
            if let icon = media.appIcon { Image(nsImage: icon).resizable().interpolation(.high).frame(width: 14, height: 14) }
            Text(media.appName).lineLimit(1)
            MediaVisualizer(width: 14, height: 10).opacity(media.playing ? 1 : 0.4)
            if SleepTimer.shared.end != nil {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    Label(SleepTimer.shared.line(now: context.date) ?? "", systemImage: "moon.zzz.fill").lineLimit(1).foregroundStyle(Ink.alarm)
                }
            }
        }
        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.tertiary)
        .padding(.top, 2)
    }
}

private struct CopySong: View {
    @State private var copied = false
    var body: some View {
        let media = MediaModel.shared, uri = PlayedModel.shared.uri(for: media)
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(PlayedSong.words(media.title, media.artist, uri: uri), forType: .string)
            haptic()
            withAnimation(Motion.snappy) { copied = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { withAnimation(Motion.snappy) { copied = false } }
        } label: {
            Image(systemName: copied ? "checkmark" : (uri == nil ? "doc.on.doc" : "link")).font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(copied ? Ink.focus : Ink.secondary).contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(IconButtonStyle(size: 30))
        .help(uri == nil ? "Copy the title" : "Copy the song's link").accessibilityLabel(uri == nil ? "Copy the title" : "Copy the song's link")
    }
}

private struct SleepMenu: View {
    @State private var hover = false
    var body: some View {
        let timer = SleepTimer.shared, on = timer.end != nil
        Menu {
            Section("Stop playing") {
                ForEach([15, 30, 45, 60], id: \.self) { m in Button("In \(m) minutes") { timer.set(minutes: m); haptic() } }
                if MediaModel.shared.duration > 0 { Button("When this ends") { timer.setSong(); haptic() } }
            }
            if on { Button("Cancel the Timer") { timer.cancel() } }
        } label: {
            Image(systemName: on ? "moon.zzz.fill" : "moon.zzz").font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(on ? Ink.alarm : (hover ? Ink.primary : Ink.secondary))
                .frame(width: 30, height: 30).background(Circle().fill(hover ? Ink.fillHover : .clear)).contentShape(Circle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .onHover { hover = $0 }
        .help("Stop playing after a while").accessibilityLabel("Sleep timer")
    }
}

/// White and round, so the main button is easy to find.
private struct RoundPlayStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.frame(width: 40, height: 40).background(Circle().fill(Color.white.opacity(configuration.isPressed ? 0.8 : 1)))
            .contentShape(Circle()).scaleEffect(configuration.isPressed ? 0.93 : 1).animation(Motion.snappy, value: configuration.isPressed)
    }
}

/// Volume on the left, playback in the middle, output on the right.
private struct PlayerControls: View {
    var body: some View {
        let media = MediaModel.shared, skips = media.skips15
        ZStack {
            HStack { VolumeControl(); Spacer(); OutputPicker() }
            HStack(spacing: 10) {
                if let shuffle = media.shuffle, !skips { mode("shuffle", on: shuffle, "Shuffle") { MediaEngine.shared.setShuffle(!shuffle) } }
                step(skips ? "gobackward.15" : "backward.fill", skips ? "Back 15 seconds" : "Previous") {
                    skips ? media.scrub(to: max(0, media.elapsed() - 15)) : MediaEngine.shared.previous()
                }
                Button { MediaEngine.shared.toggle(); haptic() } label: {
                    Image(systemName: media.playing ? "pause.fill" : "play.fill").font(.system(size: 17, weight: .bold)).foregroundStyle(.black)
                        .contentTransition(.symbolEffect(.replace.offUp))
                }
                .buttonStyle(RoundPlayStyle())
                .keyboardShortcut(.space, modifiers: [])
                .accessibilityLabel(media.playing ? "Pause" : "Play")
                step(skips ? "goforward.15" : "forward.fill", skips ? "Forward 15 seconds" : "Next") {
                    skips ? media.scrub(to: min(media.duration, media.elapsed() + 15)) : MediaEngine.shared.next()
                }
                if let again = media.repeats, !skips {
                    mode(again == 2 ? "repeat.1" : "repeat", on: again != 1, again == 1 ? "Repeat all" : (again == 3 ? "Repeat this song" : "Stop repeating")) {
                        MediaEngine.shared.setRepeat(MediaModel.nextRepeat(again))
                    }
                }
            }
        }
        .frame(height: 40)
    }

    private func step(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 16, weight: .semibold)) }
            .buttonStyle(IconButtonStyle(size: 34)).disabled(!MediaModel.shared.canSkip).help(name).accessibilityLabel(name)
    }

    private func mode(_ symbol: String, on: Bool, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button { action(); haptic() } label: { Image(systemName: symbol).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(on ? MediaModel.shared.accent : Ink.tertiary) }
            .buttonStyle(IconButtonStyle(size: 28)).help(name).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The covers of the songs before. Rest the pointer on one to read its name, click it to play it.
private struct PlayedStrip: View {
    let songs: [PlayedSong]
    @State private var over: PlayedSong?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(songs.prefix(6)) { song in
                Button { PlayedModel.shared.play(song); haptic() } label: {
                    ArtworkView(image: PlayedModel.shared.cover(song), size: 34, radius: 8, badge: false).opacity(over == nil || over == song ? 1 : 0.55)
                }
                .buttonStyle(HoverLiftStyle())
                .onHover { inside in if inside { over = song } else if over == song { over = nil } }
                .accessibilityLabel("Play \(song.title) by \(song.artist)")
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(over?.title ?? "Played before").font(.system(size: 12, weight: .semibold)).foregroundStyle(over == nil ? Ink.tertiary : Ink.primary)
                if let over { Text(over.artist).font(.system(size: 11)).foregroundStyle(Ink.secondary) }
            }
            .lineLimit(1).truncationMode(.tail).padding(.leading, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: PlayerLayout.strip)
        .animation(.easeOut(duration: 0.12), value: over)
    }
}
