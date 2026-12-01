import UIKit
import AVKit
import AVFoundation
import CoreMedia

// MARK: - Drawing the floating window

enum OverlayRenderer {
    static let size = CGSize(width: 640, height: 360)

    static let bg = UIColor(red: 0.06, green: 0.09, blue: 0.11, alpha: 1)
    static let dim = UIColor(red: 0.16, green: 0.21, blue: 0.25, alpha: 1)
    static let teal = UIColor(red: 0.17, green: 0.76, blue: 0.68, alpha: 1)
    static let red = UIColor(red: 1.0, green: 0.42, blue: 0.32, alpha: 1)

    // Floating-window palette: chosen for contrast, not to match the game
    static let board = UIColor(red: 0.02, green: 0.03, blue: 0.04, alpha: 1)
    static let offTile = UIColor(red: 0.13, green: 0.15, blue: 0.17, alpha: 1)
    static let pathTile = UIColor.white
    static let startTile = UIColor(red: 0.13, green: 0.88, blue: 0.42, alpha: 1)
    static let arrow = UIColor(red: 1.0, green: 0.84, blue: 0.04, alpha: 1)
    static let ink = UIColor(red: 0.02, green: 0.03, blue: 0.04, alpha: 1)

    static func render(_ s: Engine.Snapshot, rage: Bool, pulse: Bool = false) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let g = ctx.cgContext
            board.setFill()
            g.fill(CGRect(origin: .zero, size: size))
            let cur = s.current

            // Wide layout: mini board on the left (same layout as the real one), word on the right.
            // Word is lowercase on purpose, so the screen reader never mistakes it for board tiles.
            let panel = CGRect(x: 362, y: 0, width: 270, height: size.height)
            let title = cur?.word ?? (s.queue.isEmpty ? "waiting…" : "all done")
            let fontSize = min(64, panel.width / max(1, CGFloat(title.count) * 0.62))
            drawText(title, in: CGRect(x: panel.minX, y: 70, width: panel.width, height: 90),
                     font: .systemFont(ofSize: fontSize, weight: .black), color: .white)
            if let cur {
                drawText("+\(cur.points)", in: CGRect(x: panel.minX, y: 165, width: panel.width, height: 40),
                         font: .monospacedSystemFont(ofSize: 32, weight: .heavy), color: rage ? red : startTile)
                drawText("#\(s.index + 1) / \(s.queue.count)", in: CGRect(x: panel.minX, y: 220, width: panel.width, height: 30),
                         font: .monospacedSystemFont(ofSize: 20, weight: .semibold), color: UIColor(white: 0.75, alpha: 1))
                drawText("\(s.earned) pts", in: CGRect(x: panel.minX, y: 255, width: panel.width, height: 30),
                         font: .monospacedSystemFont(ofSize: 20, weight: .semibold), color: UIColor(white: 0.75, alpha: 1))
            } else {
                drawText(s.status, in: CGRect(x: panel.minX, y: 170, width: panel.width, height: 60),
                         font: .systemFont(ofSize: 18, weight: .semibold), color: UIColor(white: 0.75, alpha: 1))
            }

            let n = max(1, s.n)
            guard s.letters.count == n * n else { return }
            let area = CGRect(x: 10, y: 10, width: 340, height: 340)
            let gap: CGFloat = n >= 5 ? 6 : 9
            let cell = (area.width - gap * CGFloat(n - 1)) / CGFloat(n)
            func rect(_ i: Int) -> CGRect {
                CGRect(x: area.minX + CGFloat(i % n) * (cell + gap),
                       y: area.minY + CGFloat(i / n) * (cell + gap), width: cell, height: cell)
            }
            let path = cur?.path ?? []
            let radius = cell * 0.14

            for i in 0..<(n * n) {
                let r = rect(i)
                let order = path.firstIndex(of: i)
                let fill: UIColor = order == 0 ? startTile : (order != nil ? pathTile : offTile)
                fill.setFill()
                UIBezierPath(roundedRect: r, cornerRadius: radius).fill()
                let letterColor: UIColor = order == nil ? UIColor(white: 0.38, alpha: 1) : ink
                drawText(String(s.letters[i]).lowercased(),
                         in: CGRect(x: r.minX, y: r.midY - cell * 0.34, width: cell, height: cell * 0.68),
                         font: .systemFont(ofSize: cell * 0.5, weight: .heavy), color: letterColor)
                if i < s.lit.count, s.lit[i] {
                    UIColor(red: 0.3, green: 0.6, blue: 1, alpha: 1).setStroke()
                    let p = UIBezierPath(roundedRect: r.insetBy(dx: 3, dy: 3), cornerRadius: radius)
                    p.lineWidth = 6
                    p.stroke()
                }
            }

            // Start tile: blinking ring
            if let first = path.first {
                let r = rect(first)
                (pulse ? UIColor.white : arrow).setStroke()
                let ring = UIBezierPath(roundedRect: r.insetBy(dx: -5, dy: -5), cornerRadius: radius + 5)
                ring.lineWidth = pulse ? 9 : 6
                ring.stroke()
            }

            // Arrows: thick yellow with a black outline
            if path.count > 1 {
                let centers = path.map { CGPoint(x: rect($0).midX, y: rect($0).midY) }
                for k in 0..<(centers.count - 1) {
                    let a = centers[k], b = centers[k + 1]
                    let dx = b.x - a.x, dy = b.y - a.y
                    let len = max(1, hypot(dx, dy))
                    let ux = dx / len, uy = dy / len
                    let startPt = CGPoint(x: a.x + ux * cell * 0.22, y: a.y + uy * cell * 0.22)
                    let end = CGPoint(x: b.x - ux * cell * 0.36, y: b.y - uy * cell * 0.36)
                    let head: CGFloat = 28
                    let tip = CGPoint(x: end.x + ux * head * 0.75, y: end.y + uy * head * 0.75)
                    let left = CGPoint(x: end.x - uy * head * 0.62, y: end.y + ux * head * 0.62)
                    let right = CGPoint(x: end.x + uy * head * 0.62, y: end.y - ux * head * 0.62)
                    for (w, color) in [(CGFloat(20), ink), (CGFloat(11), arrow)] {
                        g.setStrokeColor(color.cgColor)
                        g.setLineWidth(w)
                        g.setLineCap(.round)
                        g.setLineJoin(.round)
                        g.move(to: startPt)
                        g.addLine(to: end)
                        g.strokePath()
                        g.setFillColor(color.cgColor)
                        g.move(to: tip)
                        g.addLine(to: left)
                        g.addLine(to: right)
                        g.closePath()
                        if w > 15 {
                            g.setLineWidth(10)
                            g.drawPath(using: .fillStroke)
                        } else {
                            g.fillPath()
                        }
                    }
                }
            }

            // Step numbers in a small dark badge so they read on any tile
            for (k, i) in path.enumerated() {
                let r = rect(i)
                let badge = CGRect(x: r.minX + 4, y: r.minY + 4, width: 26, height: 22)
                ink.withAlphaComponent(0.85).setFill()
                UIBezierPath(roundedRect: badge, cornerRadius: 8).fill()
                drawText("\(k + 1)", in: badge, font: .monospacedSystemFont(ofSize: 15, weight: .bold),
                         color: k == 0 ? startTile : .white)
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
