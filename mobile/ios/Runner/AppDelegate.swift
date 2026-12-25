import AVFoundation
import Flutter
import Network
import Speech
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var awdlPlugin: AwdlChannelHandler?
  private var speechPlugin: SpeechChannelHandler?
  private var keyboardPlugin: NativeKeyboardHandler?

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

    let kbd = NativeKeyboardHandler()
    kbd.register(with: messenger)
    self.keyboardPlugin = kbd
  }
}

/// Native iOS AWDL (Apple Wireless Direct Link) client over Network.framework.
/// Discovers `_lazydeck._tcp` with `includePeerToPeer = true` and streams binary frames
/// to/from Flutter without going through the Wi-Fi router (bypasses AP isolation).
final class AwdlChannelHandler: NSObject, FlutterStreamHandler {
  private let queue = DispatchQueue(label: "com.kral.lazydeck.ios.awdl", qos: .userInteractive)
  private var browser: NWBrowser?
  private var connection: NWConnection?
  private var eventSink: FlutterEventSink?
  private var active = false

  private var targetHostName: String = ""

  func register(with messenger: FlutterBinaryMessenger) {
    let method = FlutterMethodChannel(name: "com.kral.lazydeck/awdl", binaryMessenger: messenger)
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

    let events = FlutterEventChannel(name: "com.kral.lazydeck/awdl_events", binaryMessenger: messenger)
    events.setStreamHandler(self)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    queue.async { [weak self] in
      guard let self, let conn = self.connection, case .ready = conn.state else { return }
      let awdl = conn.currentPath?.availableInterfaces.contains { $0.name.hasPrefix("awdl") } == true
        self.emit(["type": "connected", "route": awdl ? "AWDL" : "Bonjour"])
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
        if self.targetHostName != preferredHost { self.cursor = 0 }
        self.targetHostName = preferredHost
      }
      self.active = true
      self.browser?.cancel()

      let params = NWParameters()
      params.includePeerToPeer = true
      let b = NWBrowser(for: .bonjour(type: "_lazydeck._tcp", domain: nil), using: params)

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
    let isAwdlBridge = lower.contains("lazydeck-awdl-")
    // Lower tuple sorts first:
    // 0: AWDL P2P bridge matching paired Mac name
    // 1: Bonjour matching the selected computer
    // 2: Other AWDL bridges
    // 3: Other _lazydeck._tcp endpoints
    let rank: Int
    switch (isAwdlBridge, matchesHost) {
    case (true, true): rank = 0
    case (true, false): rank = 2
    case (false, true): rank = 1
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
        let awdl = conn.currentPath?.availableInterfaces.contains { $0.name.hasPrefix("awdl") } == true
        self.emit(["type": "connected", "route": awdl ? "AWDL" : "Bonjour"])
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
  private var sessionToken: UInt64 = 0

  func register(with messenger: FlutterBinaryMessenger) {
    let method = FlutterMethodChannel(name: "com.kral.lazydeck/speech", binaryMessenger: messenger)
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

    let events = FlutterEventChannel(name: "com.kral.lazydeck/speech_events", binaryMessenger: messenger)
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
      guard format.sampleRate > 0 && format.channelCount > 0 else {
        _ = stopRecording(cancelled: true, notify: false)
        return false
      }
      inputNode.removeTap(onBus: 0)
      inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
        req.append(buffer)
      }

      audioEngine.prepare()
      try audioEngine.start()
      isRecording = true
      sessionToken &+= 1
      let activeToken = sessionToken

      recognitionTask = recognizer.recognitionTask(with: req) { [weak self] res, err in
        DispatchQueue.main.async {
          guard let self = self, self.sessionToken == activeToken else { return }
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
      }
      emit(["type": "started"])
      return true
    } catch {
      _ = stopRecording(cancelled: true, notify: false)
      return false
    }
  }

  private func stopRecording(cancelled: Bool, notify: Bool = true) -> String {
    sessionToken &+= 1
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
    let methods = FlutterMethodChannel(name: "com.kral.lazydeck/ble", binaryMessenger: messenger)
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
    FlutterEventChannel(name: "com.kral.lazydeck/ble_events", binaryMessenger: messenger)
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
      let rx = CBMutableCharacteristic(type: rxID, properties: [.write, .writeWithoutResponse],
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
    for request in requests {
      let valid = request.central.identifier == peer.identifier &&
          request.characteristic.uuid == rxID && request.offset == 0
      if valid, let bytes = request.value {
        sink?(["type": "data", "bytes": FlutterStandardTypedData(bytes: bytes)])
      }
      peripheral.respond(to: request, withResult: valid ? .success : .requestNotSupported)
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

// MARK: - Native UIKit Dual-Mode Keyboard (inputAccessoryView + inputView + reloadInputViews)

/// True zero-animation instant switching between system IME and 2-page physical Mac keyboard,
/// using UIKit's native `UITextField.inputView` + `reloadInputViews()` (same technique as UU Remote).
final class NativeKeyboardHandler: NSObject, FlutterStreamHandler, UITextFieldDelegate, UIScrollViewDelegate {
  private static let sentinel = "\u{200B}"
  private let accessoryHeight: CGFloat = 44

  private var eventSink: FlutterEventSink?
  private var isOpen = false
  private var isComputerMode = false
  private var measuredImeBodyHeight: CGFloat = 292
  private var internalUpdating = false

  private var comboMode = false
  private var modCtrl = false
  private var modShift = false
  private var modOption = false
  private var modCmd = false

  private lazy var hiddenField: UITextField = {
    let tf = UITextField(frame: CGRect(x: -100, y: -100, width: 10, height: 10))
    tf.alpha = 0.01
    tf.autocorrectionType = .default
    tf.autocapitalizationType = .none
    tf.spellCheckingType = .default
    tf.keyboardAppearance = .default // Always follows iOS system light/dark mode
    tf.returnKeyType = .send
    tf.delegate = self
    tf.text = Self.sentinel
    tf.addTarget(self, action: #selector(textDidChange), for: .editingChanged)
    tf.inputAccessoryView = accessoryBar
    return tf
  }()

  private lazy var accessoryBar: UIView = buildAccessoryBar()
  private var imeTabBtn: UIButton?
  private var compTabBtn: UIButton?
  private var imeIndicator: UIView?
  private var compIndicator: UIView?

  private var computerInputView: UIInputView?
  private var builtComputerHeight: CGFloat = 0
  private var computerHeightConstraint: NSLayoutConstraint?
  private var comboBoxView: UIView?
  private var comboCheckImg: UIImageView?
  private var modButtons: [String: UIButton] = [:]
  private var pageDots: [UIView] = []

  func register(with messenger: FlutterBinaryMessenger) {
    let method = FlutterMethodChannel(name: "com.kral.lazydeck/keyboard", binaryMessenger: messenger)
    method.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      DispatchQueue.main.async {
        switch call.method {
        case "toggle":
          if self.isOpen { self.close() } else { self.openIme() }
          result(self.isOpen)
        case "open":
          self.openIme()
          result(true)
        case "close":
          self.close()
          result(true)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    let events = FlutterEventChannel(name: "com.kral.lazydeck/keyboard_events", binaryMessenger: messenger)
    events.setStreamHandler(self)

    NotificationCenter.default.addObserver(
      self,
      selector: #selector(keyboardFrameChanged(_:)),
      name: UIResponder.keyboardWillChangeFrameNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(keyboardFrameChanged(_:)),
      name: UIResponder.keyboardDidChangeFrameNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(keyboardDidHide(_:)),
      name: UIResponder.keyboardDidHideNotification,
      object: nil
    )
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }

  private func ensureAttached() {
    guard hiddenField.superview == nil else { return }
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.flatMap(\.windows).first
    window?.rootViewController?.view.addSubview(hiddenField)
  }

  private func openIme() {
    ensureAttached()
    guard hiddenField.superview != nil else { return }
    isComputerMode = false
    updateTabAppearance()
    resetSentinel()
    hiddenField.inputView = nil
    let focused: Bool
    if hiddenField.isFirstResponder {
      UIView.performWithoutAnimation {
        hiddenField.reloadInputViews()
      }
      focused = true
    } else {
      focused = hiddenField.becomeFirstResponder()
    }
    isOpen = focused
    if focused {
      emit(["type": "state", "open": true])
    }
  }

  private func switchToIme() {
    guard isOpen, isComputerMode else { return }
    isComputerMode = false
    updateTabAppearance()
    hiddenField.inputView = nil
    if hiddenField.isFirstResponder {
      // Do not mutate text/selection before reloadInputViews(): third-party iOS
      // Keyboard Extensions (XPC remote views) can stall rendering if text changes mid-swap.
      hiddenField.reloadInputViews()
      DispatchQueue.main.async { [weak self] in
        guard let self, self.isOpen, !self.isComputerMode else { return }
        self.resetSentinel()
      }
    } else {
      resetSentinel()
      hiddenField.becomeFirstResponder()
    }
  }

  private func switchToComputer() {
    guard isOpen, !isComputerMode else { return }
    isComputerMode = true
    updateTabAppearance()
    if abs(builtComputerHeight - measuredImeBodyHeight) >= 0.5 {
      computerInputView = nil
      modButtons.removeAll()
      pageDots.removeAll()
    }
    let iv = ensureComputerInputView()
    if hiddenField.isFirstResponder {
      UIView.performWithoutAnimation {
        hiddenField.inputView = iv
        hiddenField.reloadInputViews()
      }
    } else {
      hiddenField.inputView = iv
      hiddenField.becomeFirstResponder()
    }
  }

  private func close() {
    isOpen = false
    isComputerMode = false
    hiddenField.resignFirstResponder()
    emit(["type": "state", "open": false])
  }

  @objc private func keyboardFrameChanged(_ note: Notification) {
    guard isOpen, !isComputerMode,
          let endFrame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
    let screenH = UIScreen.main.bounds.height
    let visibleH = screenH - endFrame.origin.y
    let bodyH = visibleH - accessoryHeight
    // Calibrate exact live mobile IME body height (handles any 3rd-party IME or height switch)
    if bodyH >= 180 && bodyH <= 460 {
      measuredImeBodyHeight = bodyH
      computerHeightConstraint?.constant = bodyH
    }
  }

  @objc private func keyboardDidHide(_ note: Notification) {
    if isOpen && !hiddenField.isFirstResponder {
      isOpen = false
      isComputerMode = false
      emit(["type": "state", "open": false])
    }
  }

  // MARK: - Live IME Text Forwarding

  private func resetSentinel() {
    internalUpdating = true
    hiddenField.text = Self.sentinel
    if let end = hiddenField.endOfDocument as UITextPosition? {
      hiddenField.selectedTextRange = hiddenField.textRange(from: end, to: end)
    }
    internalUpdating = false
  }

  @objc private func textDidChange() {
    guard !internalUpdating, !isComputerMode else { return }
    if let marked = hiddenField.markedTextRange, !marked.isEmpty {
      return // Wait until Chinese/Japanese IME candidate selection finishes
    }
    let raw = hiddenField.text ?? ""
    if raw.isEmpty {
      emit(["type": "key", "id": "__key_backspace"])
      resetSentinel()
      return
    }
    let clean = raw.replacingOccurrences(of: Self.sentinel, with: "")
    if !clean.isEmpty {
      emit(["type": "text", "text": clean])
    }
    resetSentinel()
  }

  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    emit(["type": "key", "id": "__key_return"])
    resetSentinel()
    return false
  }

  // MARK: - Accessory Bar ([输入法 | 电脑键盘 | ⊗])

  private func buildAccessoryBar() -> UIView {
    let barColor = UIColor(red: 0x23/255, green: 0x25/255, blue: 0x2A/255, alpha: 1)
    let bar = UIView(frame: CGRect(x: 0, y: 0, width: UIScreen.main.bounds.width, height: accessoryHeight))
    bar.backgroundColor = barColor
    bar.clipsToBounds = false

    // Extend a matching opaque skirt below the accessory bar to seamlessly fill
    // the corner gaps above iOS's rounded keyboard without exposing the background.
    let cornerFillSkirt = UIView()
    cornerFillSkirt.backgroundColor = barColor
    cornerFillSkirt.isUserInteractionEnabled = false
    cornerFillSkirt.translatesAutoresizingMaskIntoConstraints = false
    bar.addSubview(cornerFillSkirt)

    let topBorder = UIView()
    topBorder.backgroundColor = UIColor(red: 0x34/255, green: 0x37/255, blue: 0x3F/255, alpha: 1)
    topBorder.translatesAutoresizingMaskIntoConstraints = false
    bar.addSubview(topBorder)

    let imeBtn = UIButton(type: .system)
    imeBtn.setTitle("手机键盘", for: .normal)
    imeBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
    imeBtn.addTarget(self, action: #selector(onTapImeTab), for: .touchUpInside)
    imeBtn.translatesAutoresizingMaskIntoConstraints = false
    self.imeTabBtn = imeBtn

    let compBtn = UIButton(type: .system)
    compBtn.setTitle("电脑键盘", for: .normal)
    compBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
    compBtn.addTarget(self, action: #selector(onTapCompTab), for: .touchUpInside)
    compBtn.translatesAutoresizingMaskIntoConstraints = false
    self.compTabBtn = compBtn

    let imeLine = UIView()
    imeLine.backgroundColor = UIColor(red: 0x4B/255, green: 0x8B/255, blue: 0xFF/255, alpha: 1)
    imeLine.layer.cornerRadius = 1.2
    imeLine.translatesAutoresizingMaskIntoConstraints = false
    self.imeIndicator = imeLine

    let compLine = UIView()
    compLine.backgroundColor = UIColor(red: 0x4B/255, green: 0x8B/255, blue: 0xFF/255, alpha: 1)
    compLine.layer.cornerRadius = 1.2
    compLine.translatesAutoresizingMaskIntoConstraints = false
    self.compIndicator = compLine

    let closeBtn = UIButton(type: .system)
    closeBtn.backgroundColor = UIColor(red: 0xD6/255, green: 0xD8/255, blue: 0xDE/255, alpha: 1)
    closeBtn.layer.cornerRadius = 12
    closeBtn.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)), for: .normal)
    closeBtn.tintColor = UIColor(red: 0x23/255, green: 0x25/255, blue: 0x2A/255, alpha: 1)
    closeBtn.addTarget(self, action: #selector(onTapClose), for: .touchUpInside)
    closeBtn.translatesAutoresizingMaskIntoConstraints = false

    bar.addSubview(imeBtn)
    bar.addSubview(compBtn)
    bar.addSubview(imeLine)
    bar.addSubview(compLine)
    bar.addSubview(closeBtn)

    NSLayoutConstraint.activate([
      cornerFillSkirt.topAnchor.constraint(equalTo: bar.bottomAnchor),
      cornerFillSkirt.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
      cornerFillSkirt.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
      cornerFillSkirt.heightAnchor.constraint(equalToConstant: 28),

      topBorder.topAnchor.constraint(equalTo: bar.topAnchor),
      topBorder.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
      topBorder.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
      topBorder.heightAnchor.constraint(equalToConstant: 0.6),

      closeBtn.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -14),
      closeBtn.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
      closeBtn.widthAnchor.constraint(equalToConstant: 24),
      closeBtn.heightAnchor.constraint(equalToConstant: 24),

      imeBtn.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12),
      imeBtn.topAnchor.constraint(equalTo: bar.topAnchor),
      imeBtn.bottomAnchor.constraint(equalTo: bar.bottomAnchor),

      compBtn.leadingAnchor.constraint(equalTo: imeBtn.trailingAnchor),
      compBtn.trailingAnchor.constraint(equalTo: closeBtn.leadingAnchor, constant: -10),
      compBtn.topAnchor.constraint(equalTo: bar.topAnchor),
      compBtn.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
      imeBtn.widthAnchor.constraint(equalTo: compBtn.widthAnchor),

      imeLine.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -4),
      imeLine.centerXAnchor.constraint(equalTo: imeBtn.centerXAnchor),
      imeLine.widthAnchor.constraint(equalToConstant: 56),
      imeLine.heightAnchor.constraint(equalToConstant: 2.2),

      compLine.bottomAnchor.constraint(equalTo: bar.bottomAnchor, constant: -4),
      compLine.centerXAnchor.constraint(equalTo: compBtn.centerXAnchor),
      compLine.widthAnchor.constraint(equalToConstant: 56),
      compLine.heightAnchor.constraint(equalToConstant: 2.2),
    ])

    updateTabAppearance()
    return bar
  }

  private func updateTabAppearance() {
    let activeColor = UIColor(red: 0x4B/255, green: 0x8B/255, blue: 0xFF/255, alpha: 1)
    let normalColor = UIColor(red: 0xE6/255, green: 0xE8/255, blue: 0xEE/255, alpha: 1)
    imeTabBtn?.setTitleColor(isComputerMode ? normalColor : activeColor, for: .normal)
    compTabBtn?.setTitleColor(isComputerMode ? activeColor : normalColor, for: .normal)
    imeIndicator?.isHidden = isComputerMode
    compIndicator?.isHidden = !isComputerMode
  }

  @objc private func onTapImeTab() { switchToIme() }
  @objc private func onTapCompTab() { switchToComputer() }
  @objc private func onTapClose() { close() }

  // MARK: - UU-Style Native Computer Keyboard InputView

  private func ensureComputerInputView() -> UIInputView {
    if let existing = computerInputView { return existing }
    let w = UIScreen.main.bounds.width
    let iv = UIInputView(frame: CGRect(x: 0, y: 0, width: w, height: measuredImeBodyHeight), inputViewStyle: .keyboard)
    iv.backgroundColor = UIColor(red: 0x0A/255, green: 0x0A/255, blue: 0x0C/255, alpha: 1)
    iv.allowsSelfSizing = true

    let container = UIView()
    container.translatesAutoresizingMaskIntoConstraints = false
    iv.addSubview(container)
    let hc = container.heightAnchor.constraint(equalToConstant: measuredImeBodyHeight)
    hc.priority = .required
    self.computerHeightConstraint = hc

    let modRow = buildModifierRow()
    modRow.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(modRow)

    let pager = UIScrollView()
    pager.isPagingEnabled = true
    pager.showsHorizontalScrollIndicator = false
    pager.delegate = self
    pager.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(pager)

    let page1 = buildMainPage()
    let page2 = buildFunctionPage()
    page1.translatesAutoresizingMaskIntoConstraints = false
    page2.translatesAutoresizingMaskIntoConstraints = false
    pager.addSubview(page1)
    pager.addSubview(page2)

    let dotStack = UIStackView()
    dotStack.axis = .horizontal
    dotStack.spacing = 8
    dotStack.translatesAutoresizingMaskIntoConstraints = false
    pageDots = (0..<2).map { i in
      let d = UIView()
      d.layer.cornerRadius = 1.8
      d.backgroundColor = i == 0 ? .white : UIColor(red: 0x55/255, green: 0x58/255, blue: 0x60/255, alpha: 1)
      d.translatesAutoresizingMaskIntoConstraints = false
      d.widthAnchor.constraint(equalToConstant: 22).isActive = true
      d.heightAnchor.constraint(equalToConstant: 3.5).isActive = true
      return d
    }
    pageDots.forEach { dotStack.addArrangedSubview($0) }
    container.addSubview(dotStack)

    let safeBottom: CGFloat = (UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.windows.first?.safeAreaInsets.bottom ?? 20)
    let bottomMargin = max(safeBottom, 8)

    NSLayoutConstraint.activate([
      container.topAnchor.constraint(equalTo: iv.topAnchor),
      container.leadingAnchor.constraint(equalTo: iv.leadingAnchor),
      container.trailingAnchor.constraint(equalTo: iv.trailingAnchor),
      container.bottomAnchor.constraint(equalTo: iv.bottomAnchor),
      hc,

      modRow.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
      modRow.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 6),
      modRow.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -6),
      modRow.heightAnchor.constraint(equalToConstant: 38),

      dotStack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -bottomMargin),
      dotStack.centerXAnchor.constraint(equalTo: container.centerXAnchor),

      pager.topAnchor.constraint(equalTo: modRow.bottomAnchor, constant: 5),
      pager.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      pager.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      pager.bottomAnchor.constraint(equalTo: dotStack.topAnchor, constant: -6),

      page1.topAnchor.constraint(equalTo: pager.contentLayoutGuide.topAnchor),
      page1.bottomAnchor.constraint(equalTo: pager.contentLayoutGuide.bottomAnchor),
      page1.leadingAnchor.constraint(equalTo: pager.contentLayoutGuide.leadingAnchor),
      page1.widthAnchor.constraint(equalTo: pager.frameLayoutGuide.widthAnchor),
      page1.heightAnchor.constraint(equalTo: pager.frameLayoutGuide.heightAnchor),

      page2.topAnchor.constraint(equalTo: pager.contentLayoutGuide.topAnchor),
      page2.bottomAnchor.constraint(equalTo: pager.contentLayoutGuide.bottomAnchor),
      page2.leadingAnchor.constraint(equalTo: page1.trailingAnchor),
      page2.trailingAnchor.constraint(equalTo: pager.contentLayoutGuide.trailingAnchor),
      page2.widthAnchor.constraint(equalTo: pager.frameLayoutGuide.widthAnchor),
      page2.heightAnchor.constraint(equalTo: pager.frameLayoutGuide.heightAnchor),
    ])

    self.computerInputView = iv
    self.builtComputerHeight = measuredImeBodyHeight
    refreshModifierVisuals()
    return iv
  }

  func scrollViewDidScroll(_ scrollView: UIScrollView) {
    let w = scrollView.bounds.width
    guard w > 0 else { return }
    let idx = Int(round(scrollView.contentOffset.x / w))
    for (i, d) in pageDots.enumerated() {
      d.backgroundColor = i == idx ? .white : UIColor(red: 0x55/255, green: 0x58/255, blue: 0x60/255, alpha: 1)
    }
  }

  private func buildModifierRow() -> UIView {
    let stack = UIStackView()
    stack.axis = .horizontal
    stack.spacing = 5

    let comboBtn = UIButton(type: .custom)
    comboBtn.addTarget(self, action: #selector(onTapComboMode), for: .touchUpInside)
    let box = UIView()
    box.isUserInteractionEnabled = false
    box.layer.cornerRadius = 4
    box.layer.borderWidth = 1.5
    box.layer.borderColor = UIColor(red: 0xC8/255, green: 0xCC/255, blue: 0xD6/255, alpha: 1).cgColor
    box.translatesAutoresizingMaskIntoConstraints = false
    self.comboBoxView = box

    let check = UIImageView(image: UIImage(systemName: "checkmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)))
    check.tintColor = .white
    check.isHidden = true
    check.translatesAutoresizingMaskIntoConstraints = false
    box.addSubview(check)
    self.comboCheckImg = check

    let lbl = UILabel()
    lbl.text = "组合键模式"
    lbl.textColor = UIColor(red: 0xEA/255, green: 0xEC/255, blue: 0xEF/255, alpha: 1)
    lbl.font = .systemFont(ofSize: 13.5, weight: .medium)
    lbl.translatesAutoresizingMaskIntoConstraints = false

    let inner = UIStackView(arrangedSubviews: [box, lbl])
    inner.axis = .horizontal
    inner.alignment = .center
    inner.spacing = 6
    inner.isUserInteractionEnabled = false
    inner.translatesAutoresizingMaskIntoConstraints = false
    comboBtn.addSubview(inner)
    NSLayoutConstraint.activate([
      box.widthAnchor.constraint(equalToConstant: 16),
      box.heightAnchor.constraint(equalToConstant: 16),
      check.centerXAnchor.constraint(equalTo: box.centerXAnchor),
      check.centerYAnchor.constraint(equalTo: box.centerYAnchor),
      inner.centerXAnchor.constraint(equalTo: comboBtn.centerXAnchor),
      inner.centerYAnchor.constraint(equalTo: comboBtn.centerYAnchor),
    ])

    let ctrlBtn = makeModButton("Control", tag: "ctrl")
    let shiftBtn = makeModButton("Shift", tag: "shift")
    let optBtn = makeModButton("Option", tag: "alt")
    let cmdBtn = makeModButton("⌘", tag: "cmd", fontSize: 17)

    [comboBtn, ctrlBtn, shiftBtn, optBtn, cmdBtn].forEach { stack.addArrangedSubview($0) }
    NSLayoutConstraint.activate([
      ctrlBtn.widthAnchor.constraint(equalTo: shiftBtn.widthAnchor),
      shiftBtn.widthAnchor.constraint(equalTo: optBtn.widthAnchor),
      optBtn.widthAnchor.constraint(equalTo: cmdBtn.widthAnchor),
      comboBtn.widthAnchor.constraint(equalTo: ctrlBtn.widthAnchor, multiplier: 1.75),
    ])
    return stack
  }

  private func makeModButton(_ title: String, tag: String, fontSize: CGFloat = 13.5) -> UIButton {
    let b = UIButton(type: .system)
    b.setTitle(title, for: .normal)
    b.setTitleColor(.white, for: .normal)
    b.titleLabel?.font = .systemFont(ofSize: fontSize, weight: .medium)
    b.backgroundColor = UIColor(red: 0x23/255, green: 0x25/255, blue: 0x2A/255, alpha: 1)
    b.layer.cornerRadius = 7
    b.layer.borderWidth = 0.8
    b.layer.borderColor = UIColor(red: 0x2E/255, green: 0x31/255, blue: 0x38/255, alpha: 1).cgColor
    b.accessibilityIdentifier = tag
    b.addTarget(self, action: #selector(onTapModifier(_:)), for: .touchUpInside)
    modButtons[tag] = b
    return b
  }

  @objc private func onTapComboMode() {
    comboMode.toggle()
    if !comboMode {
      modCtrl = false; modShift = false; modOption = false; modCmd = false
    }
    refreshModifierVisuals()
  }

  @objc private func onTapModifier(_ sender: UIButton) {
    switch sender.accessibilityIdentifier {
    case "ctrl": modCtrl.toggle()
    case "shift": modShift.toggle()
    case "alt": modOption.toggle()
    case "cmd": modCmd.toggle()
    default: break
    }
    refreshModifierVisuals()
  }

  private func refreshModifierVisuals() {
    let blue = UIColor(red: 0x4B/255, green: 0x8B/255, blue: 0xFF/255, alpha: 1)
    comboBoxView?.backgroundColor = comboMode ? blue : .clear
    comboBoxView?.layer.borderColor = (comboMode ? blue : UIColor(red: 0xC8/255, green: 0xCC/255, blue: 0xD6/255, alpha: 1)).cgColor
    comboCheckImg?.isHidden = !comboMode

    let states: [(String, Bool)] = [("ctrl", modCtrl), ("shift", modShift), ("alt", modOption), ("cmd", modCmd)]
    for (k, active) in states {
      guard let btn = modButtons[k] else { continue }
      btn.backgroundColor = active
        ? UIColor(red: 0x2D/255, green: 0x6B/255, blue: 0xFF/255, alpha: 1)
        : UIColor(red: 0x23/255, green: 0x25/255, blue: 0x2A/255, alpha: 1)
      btn.layer.borderColor = (active
        ? UIColor(red: 0x66/255, green: 0x99/255, blue: 0xFF/255, alpha: 1)
        : UIColor(red: 0x2E/255, green: 0x31/255, blue: 0x38/255, alpha: 1)).cgColor
    }
  }

  private func buildMainPage() -> UIView {
    let rows: [[(String, String, CGFloat)]] = [
      [("_\n-", "-", 1), ("+\n=", "=", 1), ("[ {", "[", 1), ("] }", "]", 1), ("| \\", "\\", 1), ("; :", ";", 1), ("\" '", "'", 1), ("< ,", ",", 1), ("> .", ".", 1), ("? /", "/", 1)],
      ["1","2","3","4","5","6","7","8","9","0"].map { ($0, $0, 1) },
      ["Q","W","E","R","T","Y","U","I","O","P"].map { ($0, $0.lowercased(), 1) },
      ["A","S","D","F","G","H","J","K","L"].map { ($0, $0.lowercased(), 1) } + [("←", "backspace", 1)],
      ["Z","X","C","V","B","N","M"].map { ($0, $0.lowercased(), 1) } + [("Space", "space", 1.5), ("Enter", "enter", 1.5)],
    ]
    return buildKeyGrid(rows: rows)
  }

  private func buildFunctionPage() -> UIView {
    let rows: [[(String, String, CGFloat)]] = [
      [("Esc", "esc", 1), ("Tab", "tab", 1), ("~ `", "`", 1), ("PrtScr", "prtscr", 1), ("ScrLK", "scrlk", 1), ("Pause", "pause", 1)],
      [("F1", "f1", 1), ("F2", "f2", 1), ("F3", "f3", 1), ("Ins", "ins", 1), ("Home", "home", 1), ("PgUp", "pgup", 1)],
      [("F4", "f4", 1), ("F5", "f5", 1), ("F6", "f6", 1), ("Del", "del", 1), ("End", "end", 1), ("PgDn", "pgdn", 1)],
      [("F7", "f7", 1), ("F8", "f8", 1), ("F9", "f9", 1), ("Caps", "capslock", 1), ("▲", "up", 1), ("", "", 1)],
      [("F10", "f10", 1), ("F11", "f11", 1), ("F12", "f12", 1), ("◀", "left", 1), ("▼", "down", 1), ("▶", "right", 1)],
    ]
    return buildKeyGrid(rows: rows)
  }

  private func buildKeyGrid(rows: [[(String, String, CGFloat)]]) -> UIView {
    let wrap = UIView()
    let vStack = UIStackView()
    vStack.axis = .vertical
    vStack.spacing = 5
    vStack.distribution = .fillEqually
    vStack.translatesAutoresizingMaskIntoConstraints = false
    wrap.addSubview(vStack)

    NSLayoutConstraint.activate([
      vStack.topAnchor.constraint(equalTo: wrap.topAnchor),
      vStack.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
      vStack.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 6),
      vStack.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -6),
    ])

    for row in rows {
      let hStack = UIStackView()
      hStack.axis = .horizontal
      hStack.spacing = 4
      var firstBtn: UIView?
      var firstWeight: CGFloat = 1

      for (title, code, weight) in row {
        let view: UIView
        if code.isEmpty {
          view = UIView()
        } else {
          let btn = UIButton(type: .system)
          btn.setTitle(title, for: .normal)
          btn.setTitleColor(.white, for: .normal)
          btn.titleLabel?.numberOfLines = 2
          btn.titleLabel?.textAlignment = .center
          let fontSize: CGFloat = title.contains("\n") ? 12.5 : (title.count >= 5 ? 13.5 : 15.5)
          btn.titleLabel?.font = .systemFont(ofSize: fontSize, weight: .medium)
          btn.backgroundColor = UIColor(red: 0x23/255, green: 0x25/255, blue: 0x2A/255, alpha: 1)
          btn.layer.cornerRadius = 6.5
          btn.layer.borderWidth = 0.7
          btn.layer.borderColor = UIColor(red: 0x2D/255, green: 0x30/255, blue: 0x37/255, alpha: 1).cgColor
          btn.accessibilityIdentifier = code
          btn.addTarget(self, action: #selector(onTapKey(_:)), for: .touchUpInside)
          view = btn
        }
        hStack.addArrangedSubview(view)
        if let fb = firstBtn {
          view.widthAnchor.constraint(equalTo: fb.widthAnchor, multiplier: weight / firstWeight).isActive = true
        } else {
          firstBtn = view
          firstWeight = weight
        }
      }
      vStack.addArrangedSubview(hStack)
    }
    return wrap
  }

  @objc private func onTapKey(_ sender: UIButton) {
    guard let code = sender.accessibilityIdentifier, !code.isEmpty else { return }
    var parts: [String] = []
    if modCtrl { parts.append("ctrl") }
    if modShift { parts.append("shift") }
    if modOption { parts.append("alt") }
    if modCmd { parts.append("cmd") }
    parts.append(code)
    emit(["type": "key", "id": "__hk:\(parts.joined(separator: "+"))"])

    if !comboMode && (modCtrl || modShift || modOption || modCmd) {
      modCtrl = false; modShift = false; modOption = false; modCmd = false
      refreshModifierVisuals()
    }
  }

  private func emit(_ payload: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(payload)
    }
  }
}
