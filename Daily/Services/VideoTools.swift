import Foundation
import AVFoundation
import CoreTransferable
import UniformTypeIdentifiers
import ImageIO

/// A video picked from the photo library, copied to a temporary file we own.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("pick-" + UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// Short journal videos: trimmed to 30 seconds, shrunk to a medium-quality MP4, with a still for the feed.
enum VideoTools {
    static let maxSeconds: Double = 30

    /// The part of a clip we keep: the first 30 seconds.
    static func keptDuration(of seconds: Double) -> Double {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return min(seconds, maxSeconds)
    }

    /// Turns any video file into (MP4 data, JPEG still). Nil if it can't be read.
    static func prepare(_ url: URL) async -> (video: Data, still: Data)? {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration) else { return nil }
        let kept = keptDuration(of: duration.seconds)
        guard kept > 0 else { return nil }

        let out = FileManager.default.temporaryDirectory.appendingPathComponent("clip-" + UUID().uuidString + ".mp4")
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetMediumQuality) else { return nil }
        export.outputURL = out
        export.outputFileType = .mp4
        export.shouldOptimizeForNetworkUse = true
        export.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: kept, preferredTimescale: 600))
        await export.export()
        guard export.status == .completed, let video = try? Data(contentsOf: out) else { return nil }
        try? FileManager.default.removeItem(at: out)

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1600, height: 1600)
        let time = CMTime(seconds: min(0.5, kept / 2), preferredTimescale: 600)
        guard let frame = try? await generator.image(at: time).image,
              let still = ImageTools.jpeg(frame, quality: 0.8) else { return nil }
        return (video, still)
    }

    /// Writes saved video data to a file so it can be played or shared.
    static func file(for data: Data, name: String = "Daily clip") -> URL? {
        let safe = name.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe + ".mp4")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
