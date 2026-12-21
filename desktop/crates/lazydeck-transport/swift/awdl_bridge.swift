import Foundation
import Network

/// LazyDeck macOS AWDL (Apple Wireless Direct Link) P2P Bridge.
/// Listens on `_lazydeck._tcp` with `includePeerToPeer = true` (same link layer as AirDrop)
/// and forwards bytes to the local Rust daemon TCP port. The OS selects the route.
final class AwdlBridge {
    private let targetPort: UInt16
    private let serviceName: String
    private let queue = DispatchQueue(label: "com.kral.lazydeck.awdl-bridge", qos: .userInteractive)
    private var listener: NWListener?

    init(targetPort: UInt16, serviceName: String) {
        self.targetPort = targetPort
        self.serviceName = serviceName
    }

    func start() throws {
        let tcpOpts = NWProtocolTCP.Options()
        tcpOpts.noDelay = true
        let params = NWParameters(tls: nil, tcp: tcpOpts)
        params.includePeerToPeer = true

        let l = try NWListener(using: params)
        l.service = NWListener.Service(name: serviceName, type: "_lazydeck._tcp")

        l.stateUpdateHandler = { state in
            switch state {
            case .ready:
                let portStr = l.port.map { "\($0.rawValue)" } ?? "auto"
                fputs("[AWDL] listening on _lazydeck._tcp (port=\(portStr), p2p=true)\n", stderr)
            case .failed(let err):
                fputs("[AWDL] listener failed: \(err)\n", stderr)
                exit(1)
            default:
                break
            }
        }

        l.newConnectionHandler = { [weak self] inbound in
            self?.handleInbound(inbound)
        }

        self.listener = l
        l.start(queue: queue)
    }

    private func handleInbound(_ inbound: NWConnection) {
        let localOpts = NWProtocolTCP.Options()
        localOpts.noDelay = true
        let localParams = NWParameters(tls: nil, tcp: localOpts)
        guard let port = NWEndpoint.Port(rawValue: targetPort) else {
            inbound.cancel()
            return
        }
        let outbound = NWConnection(host: "127.0.0.1", port: port, using: localParams)

        inbound.stateUpdateHandler = { state in
            if case .failed = state { outbound.cancel() }
            if case .cancelled = state { outbound.cancel() }
        }
        outbound.stateUpdateHandler = { state in
            if case .failed = state { inbound.cancel() }
            if case .cancelled = state { inbound.cancel() }
        }

        inbound.start(queue: queue)
        outbound.start(queue: queue)

        pump(from: inbound, to: outbound)
        pump(from: outbound, to: inbound)
    }

    private func pump(from src: NWConnection, to dst: NWConnection) {
        src.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            if let data = data, !data.isEmpty {
                dst.send(content: data, completion: .contentProcessed { sendErr in
                    if sendErr != nil {
                        src.cancel()
                        dst.cancel()
                    }
                })
            }
            if isComplete || error != nil {
                src.cancel()
                dst.cancel()
                return
            }
            self?.pump(from: src, to: dst)
        }
    }
}

// Stop advertising if the daemon exits without dropping its Child handle.
let parent = getppid()
guard parent > 1 else { exit(0) }
let lifetime = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .main)
lifetime.setEventHandler { exit(0) }
lifetime.resume()
guard getppid() == parent else { exit(0) }

let args = CommandLine.arguments
let port = args.count > 1 ? (UInt16(args[1]) ?? 19420) : 19420
let name = args.count > 2 ? args[2] : (Host.current().localizedName ?? "LazyDeck-Mac")

do {
    let bridge = AwdlBridge(targetPort: port, serviceName: "LazyDeck-AWDL-\(name)")
    try bridge.start()
    dispatchMain()
} catch {
    fputs("[AWDL] startup error: \(error)\n", stderr)
    exit(1)
}
