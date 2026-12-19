import Flutter
import Network
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var awdlPlugin: AwdlChannelHandler?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    let handler = AwdlChannelHandler()
    handler.register(with: messenger)
    self.awdlPlugin = handler
  }
}

/// Native iOS AWDL (Apple Wireless Direct Link) client over Network.framework.
/// Discovers `_couchpad._tcp` with `includePeerToPeer = true` and streams binary frames
/// to/from Flutter without going through the Wi-Fi router (bypasses AP isolation).
final class AwdlChannelHandler: NSObject, FlutterStreamHandler {
  private let queue = DispatchQueue(label: "com.kral.couchpad.ios.awdl", qos: .userInteractive)
  private var browser: NWBrowser?
  private var connection: NWConnection?
  private var eventSink: FlutterEventSink?
  private var active = false

  func register(with messenger: FlutterBinaryMessenger) {
    let method = FlutterMethodChannel(name: "com.kral.couchpad/awdl", binaryMessenger: messenger)
    method.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "start":
        self.startBrowsing()
        result(true)
      case "stop":
        self.stopAll()
        result(true)
      case "send":
        if let typed = call.arguments as? FlutterStandardTypedData {
          self.sendBytes(typed.data)
          result(true)
        } else {
          result(false)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let events = FlutterEventChannel(name: "com.kral.couchpad/awdl_events", binaryMessenger: messenger)
    events.setStreamHandler(self)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }

  private func startBrowsing() {
    queue.async { [weak self] in
      guard let self = self else { return }
      self.active = true
      self.browser?.cancel()

      let params = NWParameters()
      params.includePeerToPeer = true
      let b = NWBrowser(for: .bonjour(type: "_couchpad._tcp", domain: nil), using: params)

      b.browseResultsChangedHandler = { [weak self] results, _ in
        guard let self = self, self.active else { return }
        if self.connection != nil { return }
        // Prefer the AWDL-advertised service first, fall back to any _couchpad._tcp peer
        let chosen = results.first { res in
          if case .service(let name, _, _, _) = res.endpoint {
            return name.contains("AWDL")
          }
          return false
        } ?? results.first

        if let target = chosen {
          self.connect(to: target.endpoint)
        }
      }

      self.browser = b
      b.start(queue: self.queue)
    }
  }

  private func connect(to endpoint: NWEndpoint) {
    let tcpOpts = NWProtocolTCP.Options()
    tcpOpts.noDelay = true
    let params = NWParameters(tls: nil, tcp: tcpOpts)
    params.includePeerToPeer = true

    let conn = NWConnection(to: endpoint, using: params)
    self.connection = conn

    conn.stateUpdateHandler = { [weak self] state in
      guard let self = self else { return }
      switch state {
      case .ready:
        self.emit(["type": "connected"])
        self.receiveLoop(conn)
      case .failed, .cancelled:
        if self.connection === conn {
          self.connection = nil
          self.emit(["type": "disconnected"])
        }
      default:
        break
      }
    }

    conn.start(queue: queue)
  }

  private func receiveLoop(_ conn: NWConnection) {
    conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
      guard let self = self else { return }
      if let data = data, !data.isEmpty {
        self.emit([
          "type": "data",
          "bytes": FlutterStandardTypedData(bytes: data),
        ])
      }
      if isComplete || error != nil {
        conn.cancel()
        if self.connection === conn {
          self.connection = nil
          self.emit(["type": "disconnected"])
        }
        return
      }
      self.receiveLoop(conn)
    }
  }

  private func sendBytes(_ data: Data) {
    queue.async { [weak self] in
      self?.connection?.send(content: data, completion: .contentProcessed { _ in })
    }
  }

  private func stopAll() {
    queue.async { [weak self] in
      guard let self = self else { return }
      self.active = false
      self.connection?.cancel()
      self.connection = nil
      self.browser?.cancel()
      self.browser = nil
    }
  }

  private func emit(_ payload: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(payload)
    }
  }
}
