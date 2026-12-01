import Foundation
import Network
import ImageIO
import CoreGraphics

/// Receives JPEG frames from the screen-reading extension over localhost.
final class FrameServer {
    static let port: UInt16 = 47321

    var onFrame: ((CGImage) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    private let q = DispatchQueue(label: "whh.frameserver")
    private var listener: NWListener?

    func start() { q.async { self.startListener() } }

    private func startListener() {
        listener?.cancel()
        listener = nil
        guard let port = NWEndpoint.Port(rawValue: Self.port) else { return }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)

        let l: NWListener
        if let made = try? NWListener(using: params) {
            l = made
        } else if let made = try? NWListener(using: .tcp, on: port) {
            l = made
        } else {
            retry()
            return
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.retry() }
        }
        l.start(queue: q)
        listener = l
    }

    private func retry() {
        q.asyncAfter(deadline: .now() + 1) { self.startListener() }
    }

    private func accept(_ c: NWConnection) {
        c.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.onConnectionChange?(true)
            case .failed, .cancelled: self?.onConnectionChange?(false)
            default: break
            }
        }
        c.start(queue: q)
        readHeader(c)
    }

    private func readHeader(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, _, error in
            guard let self, error == nil, let data, data.count == 4 else { c.cancel(); return }
            let length = data.reduce(0) { ($0 << 8) | Int($1) }
            guard length > 0, length < 8_000_000 else { c.cancel(); return }
            c.receive(minimumIncompleteLength: length, maximumLength: length) { body, _, _, error in
                guard error == nil, let body, body.count == length else { c.cancel(); return }
                if let src = CGImageSourceCreateWithData(body as CFData, nil),
                   let image = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                    self.onFrame?(image)
                }
                self.readHeader(c)
            }
        }
    }
}
