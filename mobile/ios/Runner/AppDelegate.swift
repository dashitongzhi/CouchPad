import AVFoundation
import Flutter
import Network
import Speech
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var awdlPlugin: AwdlChannelHandler?
  private var speechPlugin: SpeechChannelHandler?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    BleChannelHandler().register(with: messenger)
    let handler = AwdlChannelHandler()
    handler.register(with: messenger)
    self.awdlPlugin = handler

    let speech = SpeechChannelHandler()
    speech.register(with: messenger)
    self.speechPlugin = speech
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

  private var targetHostName: String = ""

  func register(with messenger: FlutterBinaryMessenger) {
    let method = FlutterMethodChannel(name: "com.kral.couchpad/awdl", binaryMessenger: messenger)
    method.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "start":
        let hostHint = (call.arguments as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.startBrowsing(preferredHost: hostHint)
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
    queue.async { [weak self] in
      guard let self, let conn = self.connection, case .ready = conn.state else { return }
      self.emit(["type": "connected"])
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }

  private func startBrowsing(preferredHost: String? = nil) {
    queue.async { [weak self] in
      guard let self = self else { return }
      if let preferredHost {
        self.targetHostName = preferredHost
      }
      self.active = true
      self.browser?.cancel()

      let params = NWParameters()
      params.includePeerToPeer = true
      let b = NWBrowser(for: .bonjour(type: "_couchpad._tcp", domain: nil), using: params)

      b.browseResultsChangedHandler = { [weak self, weak b] _, _ in
        guard let self, self.browser === b else { return }
        self.tryNext()
      }
      b.stateUpdateHandler = { [weak self, weak b] state in
        guard let self, self.active, self.browser === b else { return }
        if case .failed = state {
          self.queue.asyncAfter(deadline: .now() + 2) { [weak self, weak b] in
            guard let self, self.active, self.browser === b else { return }
            self.startBrowsing()
          }
        }
      }
      self.browser = b
      b.start(queue: self.queue)
    }
  }

  private func endpointPriority(_ ep: NWEndpoint) -> (Int, String) {
    let desc = ep.debugDescription
    let lower = desc.lowercased()
    let hint = targetHostName.lowercased()
    let matchesHost = !hint.isEmpty && lower.contains(hint)
    let isAwdlBridge = lower.contains("couchpad-awdl-")
    // Lower tuple sorts first:
    // 0: AWDL P2P bridge matching paired Mac name
    // 1: Any AWDL P2P bridge (works even under AP isolation)
    // 2: mDNS matching paired Mac name
    // 3: Other _couchpad._tcp endpoints
    let rank: Int
    switch (isAwdlBridge, matchesHost) {
    case (true, true): rank = 0
    case (true, false): rank = 1
    case (false, true): rank = 2
    case (false, false): rank = 3
    }
    return (rank, desc)
  }

  // A failed connection does not necessarily change Bonjour's result set.
  private var cursor = 0
  private func tryNext() {
    guard active, connection == nil, let browser else { return }
    let peers = browser.browseResults.map { $0.endpoint }.sorted {
      endpointPriority($0) < endpointPriority($1)
    }
    guard !peers.isEmpty else { return }
    let endpoint = peers[cursor % peers.count]
    cursor &+= 1
    connect(to: endpoint)
  }

  private func failed(_ conn: NWConnection) {
    guard connection === conn else { return }
    connection = nil
    conn.cancel()
    emit(["type": "disconnected"])
    queue.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.tryNext() }
  }

  private func connect(to endpoint: NWEndpoint) {
    let tcpOpts = NWProtocolTCP.Options()
    tcpOpts.noDelay = true
    let params = NWParameters(tls: nil, tcp: tcpOpts)
    params.includePeerToPeer = true

    let conn = NWConnection(to: endpoint, using: params)
    self.connection = conn

    conn.stateUpdateHandler = { [weak self, weak conn] state in
      guard let self, let conn, self.connection === conn else { return }
      switch state {
      case .ready:
        self.emit(["type": "connected"])
        self.receiveLoop(conn)
      case .failed, .cancelled:
        self.failed(conn)
      default: break
      }
    }
    queue.asyncAfter(deadline: .now() + 4) { [weak self, weak conn] in
      guard let self, let conn, self.connection === conn else { return }
      if case .ready = conn.state { return }
      self.failed(conn)
    }
    conn.start(queue: queue)
  }

  private func receiveLoop(_ conn: NWConnection) {
    conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
      guard let self, self.connection === conn else { return }
      if let data = data, !data.isEmpty {
        self.emit([
          "type": "data",
          "bytes": FlutterStandardTypedData(bytes: data),
        ])
      }
      if isComplete || error != nil {
        self.failed(conn)
        return
      }
      self.receiveLoop(conn)
    }
  }

  private func sendBytes(_ data: Data) {
    queue.async { [weak self] in
      guard let self, let conn = self.connection else { return }
      conn.send(content: data, completion: .contentProcessed { [weak self] error in
        if error != nil { self?.failed(conn) }
      })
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

/// Native iOS on-device/Apple Speech recognizer for iPhone-mic voice input directly to Mac.
final class SpeechChannelHandler: NSObject, FlutterStreamHandler {
  private let audioEngine = AVAudioEngine()
  private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
  private var recognitionTask: SFSpeechRecognitionTask?
  private var eventSink: FlutterEventSink?
  private var latestText: String = ""
  private var isRecording: Bool = false

  func register(with messenger: FlutterBinaryMessenger) {
    let method = FlutterMethodChannel(name: "com.kral.couchpad/speech", binaryMessenger: messenger)
    method.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "start":
        let localeId = (call.arguments as? String) ?? "zh-CN"
        self.requestAndStart(localeId: localeId, result: result)
      case "stop":
        let text = self.stopRecording(cancelled: false)
        result(text)
      case "cancel":
        _ = self.stopRecording(cancelled: true)
        result("")
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    let events = FlutterEventChannel(name: "com.kral.couchpad/speech_events", binaryMessenger: messenger)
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

  private func requestAndStart(localeId: String, result: @escaping FlutterResult) {
    SFSpeechRecognizer.requestAuthorization { [weak self] authStatus in
      guard authStatus == .authorized else {
        DispatchQueue.main.async { result(false) }
        return
      }
      AVAudioSession.sharedInstance().requestRecordPermission { [weak self] granted in
        DispatchQueue.main.async {
          guard granted, let self = self else {
            result(false)
            return
          }
          let ok = self.beginSession(localeId: localeId)
          result(ok)
        }
      }
    }
  }

  private func beginSession(localeId: String) -> Bool {
    _ = stopRecording(cancelled: true, notify: false)
    latestText = ""

    let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId)) ?? SFSpeechRecognizer()
    guard let recognizer, recognizer.isAvailable else {
      return false
    }

    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement, options: .duckOthers)
      try session.setActive(true, options: .notifyOthersOnDeactivation)

      let req = SFSpeechAudioBufferRecognitionRequest()
      req.shouldReportPartialResults = true
      if #available(iOS 16.0, *) {
        req.addsPunctuation = true
      }
      self.recognitionRequest = req

      let inputNode = audioEngine.inputNode
      let format = inputNode.outputFormat(forBus: 0)
      inputNode.removeTap(onBus: 0)
      inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
        req.append(buffer)
      }

      audioEngine.prepare()
      try audioEngine.start()
      isRecording = true

      recognitionTask = recognizer.recognitionTask(with: req) { [weak self] res, err in
        guard let self = self else { return }
        if let res = res {
          self.latestText = res.bestTranscription.formattedString
          self.emit(["type": "partial", "text": self.latestText, "final": res.isFinal])
          if res.isFinal && self.isRecording {
            _ = self.stopRecording(cancelled: false)
            return
          }
        }
        if err != nil && self.isRecording {
          _ = self.stopRecording(cancelled: false)
        }
      }
      emit(["type": "started"])
      return true
    } catch {
      _ = stopRecording(cancelled: true, notify: false)
      return false
    }
  }

  private func stopRecording(cancelled: Bool, notify: Bool = true) -> String {
    let finalOut = cancelled ? "" : latestText
    if isRecording {
      isRecording = false
      audioEngine.stop()
      audioEngine.inputNode.removeTap(onBus: 0)
      recognitionRequest?.endAudio()
      recognitionTask?.cancel()
      recognitionRequest = nil
      recognitionTask = nil
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      if notify {
        emit(["type": "stopped", "text": finalOut, "cancelled": cancelled])
      }
    }
    if cancelled {
      latestText = ""
    }
    return finalOut
  }

  private func emit(_ payload: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(payload)
    }
  }
}

import CoreBluetooth

// CoreBluetooth and Flutter callbacks share the main queue.
final class BleChannelHandler: NSObject, FlutterStreamHandler, CBPeripheralManagerDelegate {
  private let serviceID = CBUUID(string: "68000001-8e22-4b11-9c33-123456789abc")
  private let rxID = CBUUID(string: "68000002-8e22-4b11-9c33-123456789abc")
  private let txID = CBUUID(string: "68000003-8e22-4b11-9c33-123456789abc")
  private var manager: CBPeripheralManager?
  private var tx: CBMutableCharacteristic?
  private var peer: CBCentral?
  private var sink: FlutterEventSink?
  private var pending = Data()
  private var blocked = false

  func register(with messenger: FlutterBinaryMessenger) {
    let methods = FlutterMethodChannel(name: "com.kral.couchpad/ble", binaryMessenger: messenger)
    methods.setMethodCallHandler { call, result in
      switch call.method {
      case "start":
        if self.manager == nil {
          self.manager = CBPeripheralManager(delegate: self, queue: .main)
        }
        result(true)
      case "stop":
        self.stop()
        result(true)
      case "send":
        guard let bytes = (call.arguments as? FlutterStandardTypedData)?.data,
              self.peer != nil, bytes.count <= 1048576 - self.pending.count else {
          result(false)
          return
        }
        self.pending.append(bytes)
        self.flush()
        result(true)
      default: result(FlutterMethodNotImplemented)
      }
    }
    FlutterEventChannel(name: "com.kral.couchpad/ble_events", binaryMessenger: messenger)
      .setStreamHandler(self)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    if peer != nil { events(["type": "connected"]) }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func disconnect() {
    pending.removeAll()
    blocked = false
    if peer != nil { sink?(["type": "disconnected"]) }
    peer = nil
  }

  private func stop() {
    disconnect()
    manager?.delegate = nil
    if manager?.state == .poweredOn {
      manager?.stopAdvertising()
      manager?.removeAllServices()
    }
    manager = nil
    tx = nil
  }

  private func fail(_ message: String) {
    sink?(["type": "error", "message": message])
    stop()
  }

  func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
    guard peripheral === manager else { return }
    switch peripheral.state {
    case .poweredOn:
      guard tx == nil else { return }
      let service = CBMutableService(type: serviceID, primary: true)
      let rx = CBMutableCharacteristic(type: rxID, properties: .writeWithoutResponse,
                                       value: nil, permissions: .writeable)
      let notify = CBMutableCharacteristic(type: txID, properties: .notify, value: nil, permissions: [])
      tx = notify
      service.characteristics = [rx, notify]
      peripheral.add(service)
    case .unknown, .resetting:
      disconnect()
      tx = nil
    default: fail("Bluetooth unavailable (state \(peripheral.state.rawValue))")
    }
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
    guard peripheral === manager else { return }
    if let error = error { return fail(error.localizedDescription) }
    peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [serviceID]])
  }

  func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
    if peripheral === manager, let error = error { fail(error.localizedDescription) }
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                         didSubscribeTo characteristic: CBCharacteristic) {
    guard peripheral === manager, characteristic.uuid == txID, peer == nil else { return }
    peer = central
    sink?(["type": "connected"])
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                         didUnsubscribeFrom characteristic: CBCharacteristic) {
    if peripheral === manager, peer?.identifier == central.identifier { disconnect() }
  }

  func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
    guard peripheral === manager, let peer = peer else { return }
    for request in requests where request.central.identifier == peer.identifier &&
        request.characteristic.uuid == rxID && request.offset == 0 {
      if let bytes = request.value {
        sink?(["type": "data", "bytes": FlutterStandardTypedData(bytes: bytes)])
      }
    }
  }

  private func flush() {
    guard !blocked, let manager = manager, let tx = tx, let peer = peer else { return }
    while !pending.isEmpty {
      let chunk = pending.prefix(20)
      guard manager.updateValue(chunk, for: tx, onSubscribedCentrals: [peer]) else {
        blocked = true
        return
      }
      pending.removeFirst(chunk.count)
    }
  }

  func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
    guard peripheral === manager else { return }
    blocked = false
    flush()
  }
}
