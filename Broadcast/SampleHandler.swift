import ReplayKit
import Network
import CoreImage
import ImageIO

/// Runs while screen broadcasting is on. Grabs ~10 frames per second,
/// shrinks them and sends them as JPEGs to the main app over localhost.
final class SampleHandler: RPBroadcastSampleHandler {
    private let port: UInt16 = 47321
    private let netQueue = DispatchQueue(label: "whh.broadcast.net")
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private var connection: NWConnection?
    private var ready = false
    private var sending = false
    private var stopped = false
    private var lastFrameTime: CFTimeInterval = 0

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        netQueue.async { self.connect() }
    }

    override func broadcastFinished() {
        netQueue.async {
            self.stopped = true
            self.connection?.cancel()
            self.connection = nil
        }
    }

    private func connect() {
        guard !stopped, let p = NWEndpoint.Port(rawValue: port) else { return }
        let c = NWConnection(host: "127.0.0.1", port: p, using: .tcp)
        c.stateUpdateHandler = { [weak self, weak c] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.ready = true
            case .waiting:
                c?.cancel()
            case .failed, .cancelled:
                self.ready = false
                self.sending = false
                if self.connection === c { self.connection = nil }
                self.netQueue.asyncAfter(deadline: .now() + 1) {
                    if self.connection == nil { self.connect() }
                }
            default:
                break
            }
        }
        connection = c
        c.start(queue: netQueue)
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        let now = CACurrentMediaTime()
        guard now - lastFrameTime >= 0.1 else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrameTime = now

        autoreleasepool {
            let width = CGFloat(CVPixelBufferGetWidth(pixelBuffer))
            guard width > 0 else { return }
            let scale = min(1.0, 720.0 / width)
            let image = CIImage(cvPixelBuffer: pixelBuffer)
                .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let options: [CIImageRepresentationOption: Any] = [
                CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.6
            ]
            guard let jpeg = ciContext.jpegRepresentation(
                of: image,
                colorSpace: CGColorSpaceCreateDeviceRGB(),
                options: options
            ) else { return }
            netQueue.async { self.send(jpeg) }
        }
    }

    private func send(_ jpeg: Data) {
        guard ready, !sending, let c = connection else { return }
        sending = true
        var length = UInt32(jpeg.count).bigEndian
        var packet = Data(bytes: &length, count: 4)
        packet.append(jpeg)
        c.send(content: packet, completion: .contentProcessed { [weak self] _ in
            self?.sending = false
        })
    }
}
