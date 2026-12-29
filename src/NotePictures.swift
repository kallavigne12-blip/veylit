// Pictures pasted into the note: a screenshot of a message, or a photo of the board.
//
// Each one is kept as a small JPEG until its cards are made, then deleted. Only Claude gets to see it.

import AppKit
import SwiftUI

enum NotePictures {
    /// More would make the answer slow.
    static let most = 4
    private static var folder: URL { P.support("Trello").appendingPathComponent("Pictures") }

    static func data(_ name: String) -> Data? { try? Data(contentsOf: folder.appendingPathComponent(name)) }
    static func image(_ name: String) -> NSImage? { NSImage(contentsOf: folder.appendingPathComponent(name)) }

    /// The pictures on the clipboard. Text wins, because Word and Excel put a picture beside the words you copy.
    static func pasted(_ board: NSPasteboard = .general) -> [Data] {
        let files = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        if !files.isEmpty { return files.prefix(most).compactMap { NSImage(contentsOf: $0) }.compactMap(shrink) }
        guard board.string(forType: .string) == nil, let raw = board.data(forType: .png) ?? board.data(forType: .tiff), let image = NSImage(data: raw) else { return [] }
        return [shrink(image)].compactMap { $0 }
    }

    /// Claude reads a picture at up to about 1568 points a side, so more is wasted.
    static func shrink(_ image: NSImage) -> Data? {
        guard let source = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = min(1, 1568 / CGFloat(max(source.width, source.height, 1)))
        let w = max(1, Int(CGFloat(source.width) * scale)), h = max(1, Int(CGFloat(source.height) * scale))
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        // JPEG has no transparency.
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: w, height: h))
        context.interpolationQuality = .high
        context.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let small = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: small).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    static func save(_ data: Data) -> String? {
        let name = UUID().uuidString + ".jpg"
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent(name), options: .atomic)
            return name
        } catch { return nil }
    }

    /// Deletes the pictures no note needs any more.
    static func clean(keep: Set<String>) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasSuffix(".jpg") && !keep.contains(name) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}

/// The pictures in the note, small, with a button to take each one out.
struct NotePictureStrip: View {
    var body: some View {
        let note = TrelloNoteModel.shared
        HStack(spacing: Space.xs) {
            ForEach(note.pictures, id: \.self) { name in
                Button { note.removePicture(name) } label: {
                    ZStack(alignment: .topTrailing) {
                        if let image = NotePictures.image(name) { Image(nsImage: image).resizable().scaledToFill() } else { Ink.well }
                        Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(.white, .black.opacity(0.6)).padding(2)
                    }
                    .frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain).help("Take this picture out").accessibilityLabel("Take this picture out")
            }
        }
    }
}

/// The text field only pastes text, so ⌘V with a picture is caught before it gets there.
struct PastesPictures: ViewModifier {
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                    let command = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command
                    guard command, event.charactersIgnoringModifiers?.lowercased() == "v" else { return event }
                    return MainActor.assumeIsolated { TrelloNoteModel.shared.pastePictures() } ? nil : event
                }
            }
            .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    }
}
