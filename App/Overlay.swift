import UIKit
import AVKit
import AVFoundation
import CoreMedia

// MARK: - Drawing the floating window

enum OverlayRenderer {
    static let size = CGSize(width: 480, height: 560)

    static let bg = UIColor(red: 0.06, green: 0.09, blue: 0.11, alpha: 1)
    static let tile = UIColor(red: 0.91, green: 0.84, blue: 0.68, alpha: 1)
    static let dim = UIColor(red: 0.16, green: 0.21, blue: 0.25, alpha: 1)
    static let teal = UIColor(red: 0.17, green: 0.76, blue: 0.68, alpha: 1)
    static let red = UIColor(red: 1.0, green: 0.42, blue: 0.32, alpha: 1)

    static func render(_ s: Engine.Snapshot, rage: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let g = ctx.cgContext
            bg.setFill()
            g.fill(CGRect(origin: .zero, size: size))
            let accent = rage ? red : teal
            let cur = s.current

            // Word (lowercase on purpose, so the screen reader never mistakes it for board tiles)
            let title = cur?.word ?? (s.queue.isEmpty ? "waiting…" : "all done")
            let fontSize = min(56, 440 / max(1, CGFloat(title.count) * 0.6))
            drawText(title, in: CGRect(x: 10, y: 14, width: 460, height: 70),
                     font: .systemFont(ofSize: fontSize, weight: .heavy), color: .white)
            let sub = cur.map { "+\($0.points)  ·  \(s.index + 1)/\(s.queue.count)  ·  \(s.earned) pts" } ?? s.status
            drawText(sub, in: CGRect(x: 10, y: 80, width: 460, height: 28),
                     font: .monospacedSystemFont(ofSize: 20, weight: .semibold),
                     color: cur == nil ? UIColor(white: 0.7, alpha: 1) : accent)

            let n = max(1, s.n)
            guard s.letters.count == n * n else { return }
            let area = CGRect(x: 20, y: 116, width: 440, height: 440)
            let gap: CGFloat = n >= 5 ? 8 : 10
            let cell = (area.width - gap * CGFloat(n - 1)) / CGFloat(n)
            func rect(_ i: Int) -> CGRect {
                CGRect(x: area.minX + CGFloat(i % n) * (cell + gap),
                       y: area.minY + CGFloat(i / n) * (cell + gap), width: cell, height: cell)
            }
            let path = cur?.path ?? []
            for i in 0..<(n * n) {
                let r = rect(i)
                let order = path.firstIndex(of: i)
                let fill: UIColor = order == 0 ? accent : (order != nil ? tile : dim)
                fill.setFill()
                UIBezierPath(roundedRect: r, cornerRadius: cell * 0.16).fill()
                if i < s.lit.count, s.lit[i] {
                    UIColor.white.setStroke()
                    let p = UIBezierPath(roundedRect: r.insetBy(dx: 2, dy: 2), cornerRadius: cell * 0.16)
                    p.lineWidth = 4
                    p.stroke()
                }
                let letterColor: UIColor = order == nil ? UIColor(white: 0.55, alpha: 1)
                    : (order == 0 ? .white : UIColor(red: 0.14, green: 0.10, blue: 0.05, alpha: 1))
                drawText(String(s.letters[i]).lowercased(),
                         in: CGRect(x: r.minX, y: r.midY - cell * 0.33, width: cell, height: cell * 0.66),
                         font: .monospacedSystemFont(ofSize: cell * 0.48, weight: .bold), color: letterColor)
                if let order {
                    drawText("\(order + 1)", in: CGRect(x: r.minX + 6, y: r.minY + 4, width: 30, height: 22),
                             font: .monospacedSystemFont(ofSize: 16, weight: .bold), color: letterColor,
                             align: .left)
                }
            }
            // arrows
            if path.count > 1 {
                let centers = path.map { CGPoint(x: rect($0).midX, y: rect($0).midY) }
                for k in 0..<(centers.count - 1) {
                    let a = centers[k], b = centers[k + 1]
                    let dx = b.x - a.x, dy = b.y - a.y
                    let len = max(1, hypot(dx, dy))
                    let ux = dx / len, uy = dy / len
                    let end = CGPoint(x: b.x - ux * cell * 0.28, y: b.y - uy * cell * 0.28)
                    for (w, color) in [(CGFloat(16), bg), (CGFloat(9), accent)] {
                        g.setStrokeColor(color.cgColor)
                        g.setLineWidth(w)
                        g.setLineCap(.round)
                        g.move(to: a)
                        g.addLine(to: end)
                        g.strokePath()
                    }
                    let head: CGFloat = 24
                    let tip = CGPoint(x: end.x + ux * head * 0.6, y: end.y + uy * head * 0.6)
                    let left = CGPoint(x: end.x - ux * head * 0.5 - uy * head * 0.6,
                                       y: end.y - uy * head * 0.5 + ux * head * 0.6)
                    let right = CGPoint(x: end.x - ux * head * 0.5 + uy * head * 0.6,
                                        y: end.y - uy * head * 0.5 - ux * head * 0.6)
                    g.setFillColor(accent.cgColor)
                    g.move(to: tip)
                    g.addLine(to: left)
                    g.addLine(to: right)
                    g.closePath()
                    g.fillPath()
                }
            }
        }
    }

    private static func drawText(_ text: String, in rect: CGRect, font: UIFont, color: UIColor,
                                 align: NSTextAlignment = .center) {
        let para = NSMutableParagraphStyle()
        para.alignment = align
        para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: para]
        let h = (text as NSString).size(withAttributes: attrs).height
        let r = CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h)
        (text as NSString).draw(in: r, withAttributes: attrs)
    }
}

// MARK: - Picture-in-Picture (the only window iOS lets float over other apps)

final class SampleBufferView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

final class PiPManager: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate, AVPictureInPictureControllerDelegate {
    let view = SampleBufferView()
    private(set) var controller: AVPictureInPictureController?
    var onSkip: ((Bool) -> Void)?
    var onPlayPause: ((Bool) -> Void)?
    var onActiveChange: ((Bool) -> Void)?
    private var paused = false

    func setup() {
        view.displayLayer.videoGravity = .resizeAspect
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: view.displayLayer,
                                                               playbackDelegate: self)
        let c = AVPictureInPictureController(contentSource: source)
        c.delegate = self
        c.canStartPictureInPictureAutomaticallyFromInline = true
        c.requiresLinearPlayback = false
        controller = c
    }

    func start() { controller?.startPictureInPicture() }

    func show(_ image: UIImage) {
        guard let cg = image.cgImage, let pb = Self.pixelBuffer(from: cg), let sb = Self.sampleBuffer(from: pb) else { return }
        let layer = view.displayLayer
        if layer.status == .failed { layer.flush() }
        layer.enqueue(sb)
    }

    // playback delegate
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        paused = !playing
        onPlayPause?(playing)
        pictureInPictureController.invalidatePlaybackState()
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: CMTime(seconds: 24 * 3600, preferredTimescale: 1))
    }

    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        paused
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        onSkip?(skipInterval.seconds > 0)
        completionHandler()
    }

    // controller delegate
    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        onActiveChange?(true)
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        onActiveChange?(false)
    }

    // buffers
    private static func pixelBuffer(from image: CGImage) -> CVPixelBuffer? {
        let w = image.width, h = image.height
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary
        ]
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb)
        guard let pb else { return nil }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pb), width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pb), space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return pb
    }

    private static func sampleBuffer(from pb: CVPixelBuffer) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb,
                                                     formatDescriptionOut: &format)
        guard let format else { return nil }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30),
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sb: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb,
                                                 formatDescription: format, sampleTiming: &timing,
                                                 sampleBufferOut: &sb)
        guard let sb else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        return sb
    }
}

// MARK: - Silent audio keeps the app awake in the background

final class SilentAudio {
    private let engine = AVAudioEngine()
    private var started = false

    func start() {
        guard !started else { return }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2) else { return }
        let source = AVAudioSourceNode { _, _, _, bufferList -> OSStatus in
            for buffer in UnsafeMutableAudioBufferListPointer(bufferList) {
                if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 0
        do {
            try engine.start()
            started = true
        } catch {
            started = false
        }
    }
}
