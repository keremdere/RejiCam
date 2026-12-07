import AVFoundation
import Photos
import ReplayKit
import UIKit

// MARK: - Galeriye kaydetme

enum GallerySaver {
    enum SaveError: LocalizedError {
        case denied
        var errorDescription: String? { "Galeriye kaydetme izni yok. Ayarlar → RejiCam → Fotoğraflar'dan izin ver." }
    }

    /// MP4 dosyasını Fotoğraflar'a ekler, sonra geçici dosyayı siler
    static func saveVideo(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw SaveError.denied }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
        try? FileManager.default.removeItem(at: url)
    }

    static func tempURL(_ prefix: String) -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let name = "\(prefix)-\(f.string(from: Date())).mp4"
            .replacingOccurrences(of: " ", with: "-")
        return FileManager.default.temporaryDirectory.appendingPathComponent(name)
    }
}

// MARK: - Kamera görüntüsünü MP4'e yazan kaydedici

/// Bir kameranın canlı görüntü karelerini (JPEG → CGImage) H.264 MP4 dosyasına yazar.
/// Kareler kendi kuyruğunda işlenir; arayüzü yavaşlatmaz.
final class FrameClipWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "rejicam.clipwriter")
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var url: URL?
    private var t0: CFTimeInterval = 0
    private var lastPTS = CMTime.invalid
    private var size = CGSize.zero
    private var active = false
    private var prefix = "RejiCam"

    func start(prefix: String) {
        queue.async {
            self.prefix = prefix
            self.writer = nil
            self.active = true
        }
    }

    func append(_ image: CGImage) {
        let now = CACurrentMediaTime()
        queue.async { self.write(image, at: now) }
    }

    /// Kaydı bitirir, dosyanın adresini döner (hiç kare gelmediyse nil)
    func finish() async -> URL? {
        await withCheckedContinuation { cont in
            queue.async {
                self.active = false
                guard let w = self.writer, let input = self.input, w.status == .writing else {
                    self.writer = nil
                    cont.resume(returning: nil)
                    return
                }
                input.markAsFinished()
                let url = self.url
                w.finishWriting {
                    cont.resume(returning: w.status == .completed ? url : nil)
                }
                self.writer = nil
            }
        }
    }

    private func write(_ image: CGImage, at time: CFTimeInterval) {
        guard active else { return }
        if writer == nil { setup(width: image.width, height: image.height, time: time) }
        guard let input, let adaptor, input.isReadyForMoreMediaData,
              let pool = adaptor.pixelBufferPool else { return }

        var pts = CMTime(seconds: time - t0, preferredTimescale: 600)
        if lastPTS.isValid && pts <= lastPTS { pts = lastPTS + CMTime(value: 1, timescale: 600) }

        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
        guard let pb else { return }
        CVPixelBufferLockBaseAddress(pb, [])
        if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb),
                               width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                               bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                               space: CGColorSpaceCreateDeviceRGB(),
                               bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
            ctx.draw(image, in: CGRect(origin: .zero, size: size))
        }
        CVPixelBufferUnlockBaseAddress(pb, [])
        if adaptor.append(pb, withPresentationTime: pts) { lastPTS = pts }
    }

    private func setup(width: Int, height: Int, time: CFTimeInterval) {
        let w = max(2, width & ~1), h = max(2, height & ~1)
        size = CGSize(width: w, height: h)
        let url = GallerySaver.tempURL(prefix)
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { active = false; return }
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: w,
            AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: w * h * 6],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w,
            kCVPixelBufferHeightKey as String: h,
        ])
        guard writer.canAdd(input) else { active = false; return }
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        self.writer = writer
        self.input = input
        self.adaptor = adaptor
        self.url = url
        t0 = time
        lastPTS = .invalid
    }
}

// MARK: - Uygulama ekranını kaydetme (iOS ekran kaydına gerek kalmadan)

@MainActor
final class ScreenRecorder: ObservableObject {
    static let shared = ScreenRecorder()

    @Published private(set) var isRecording = false
    @Published private(set) var startedAt: Date?
    @Published var message: String?

    private let sink = ScreenSink()

    func toggle() {
        if isRecording { Task { await stop() } } else { start() }
    }

    func start() {
        let rec = RPScreenRecorder.shared()
        guard rec.isAvailable else { message = "Ekran kaydı şu an kullanılamıyor"; return }
        rec.isMicrophoneEnabled = false
        sink.begin()
        let sink = self.sink
        rec.startCapture(handler: { buffer, type, _ in
            if type == .video { sink.append(buffer) }
        }, completionHandler: { [weak self] error in
            Task { @MainActor in
                if let error { self?.message = "Ekran kaydı başlamadı: \(error.localizedDescription)"; return }
                self?.isRecording = true
                self?.startedAt = Date()
            }
        })
    }

    func stop() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            RPScreenRecorder.shared().stopCapture { _ in cont.resume() }
        }
        isRecording = false
        startedAt = nil
        guard let url = await sink.finish() else { message = "Ekran kaydı boş kaldı"; return }
        do {
            try await GallerySaver.saveVideo(url)
            message = "Ekran kaydı galeriye kaydedildi"
        } catch {
            message = error.localizedDescription
        }
    }
}

/// ReplayKit'in verdiği ekran karelerini MP4'e yazar
private final class ScreenSink: @unchecked Sendable {
    private let queue = DispatchQueue(label: "rejicam.screensink")
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var url: URL?
    private var started = false

    func begin() {
        queue.sync {
            writer = nil; input = nil; started = false
            url = GallerySaver.tempURL("RejiCam-Ekran")
        }
    }

    func append(_ buffer: CMSampleBuffer) {
        queue.sync {
            guard CMSampleBufferDataIsReady(buffer) else { return }
            if writer == nil, let url, let fmt = CMSampleBufferGetFormatDescription(buffer) {
                let dims = CMVideoFormatDescriptionGetDimensions(fmt)
                guard let w = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return }
                let i = AVAssetWriterInput(mediaType: .video, outputSettings: [
                    AVVideoCodecKey: AVVideoCodecType.h264,
                    AVVideoWidthKey: Int(dims.width) & ~1,
                    AVVideoHeightKey: Int(dims.height) & ~1,
                ])
                i.expectsMediaDataInRealTime = true
                guard w.canAdd(i) else { return }
                w.add(i)
                writer = w; input = i
            }
            guard let writer, let input else { return }
            if !started {
                writer.startWriting()
                writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(buffer))
                started = true
            }
            if input.isReadyForMoreMediaData { input.append(buffer) }
        }
    }

    func finish() async -> URL? {
        await withCheckedContinuation { cont in
            queue.async {
                guard let w = self.writer, let i = self.input, self.started, w.status == .writing else {
                    cont.resume(returning: nil); return
                }
                i.markAsFinished()
                let url = self.url
                w.finishWriting { cont.resume(returning: w.status == .completed ? url : nil) }
                self.writer = nil
            }
        }
    }
}
