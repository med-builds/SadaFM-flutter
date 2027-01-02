import AVFoundation
import CallKit
import Foundation

/// Keeps LiveKit voice rooms alive in background on iOS using CallKit + AVAudioSession.
final class RoomAudioServiceImpl: NSObject, RoomAudioHostApi, CXProviderDelegate {
  private let flutterApi: RoomAudioFlutterApi
  private let callController = CXCallController()
  private let provider: CXProvider
  private var activeCallUuid: UUID?

  init(flutterApi: RoomAudioFlutterApi) {
    self.flutterApi = flutterApi
    let config = CXProviderConfiguration()
    config.supportsVideo = false
    config.maximumCallsPerCallGroup = 1
    config.maximumCallGroups = 1
    config.supportedHandleTypes = [.generic]
    config.includesCallsInRecents = false
    self.provider = CXProvider(configuration: config)
    super.init()
    self.provider.setDelegate(self, queue: nil)
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleAudioInterruption(_:)),
      name: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance()
    )
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  func startRoomAudio(
    roomId: String,
    roomTitle: String,
    isOnStage: Bool,
    isMuted: Bool,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    do {
      try configureAudioSession(isOnStage: isOnStage)
      let uuid = activeCallUuid ?? UUID()
      activeCallUuid = uuid

      let handle = CXHandle(type: .generic, value: roomTitle)
      let startAction = CXStartCallAction(call: uuid, handle: handle)
      startAction.isVideo = false
      let tx = CXTransaction(action: startAction)

      callController.request(tx) { [weak self] error in
        if let error {
          DispatchQueue.main.async { completion(.failure(error)) }
          return
        }
        let update = CXCallUpdate()
        update.localizedCallerName = roomTitle
        update.hasVideo = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsHolding = false
        self?.provider.reportCall(with: uuid, updated: update)
        self?.provider.reportOutgoingCall(with: uuid, connectedAt: Date())
        DispatchQueue.main.async { completion(.success(())) }
      }
    } catch {
      completion(.failure(error))
    }
  }

  func updateRoomAudio(
    roomTitle: String,
    isOnStage: Bool,
    isMuted: Bool,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    do {
      try configureAudioSession(isOnStage: isOnStage)
      if let uuid = activeCallUuid {
        let update = CXCallUpdate()
        update.localizedCallerName = roomTitle
        provider.reportCall(with: uuid, updated: update)
      }
      completion(.success(()))
    } catch {
      completion(.failure(error))
    }
  }

  func stopRoomAudio(completion: @escaping (Result<Void, Error>) -> Void) {
    guard let uuid = activeCallUuid else {
      completion(.success(()))
      return
    }
    activeCallUuid = nil
    let endAction = CXEndCallAction(call: uuid)
    callController.request(CXTransaction(action: endAction)) { error in
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      DispatchQueue.main.async {
        if let error {
          completion(.failure(error))
        } else {
          completion(.success(()))
        }
      }
    }
  }

  func setSpeakerphone(
    enabled: Bool,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    do {
      let session = AVAudioSession.sharedInstance()
      try session.overrideOutputAudioPort(enabled ? .speaker : .none)
      completion(.success(()))
    } catch {
      completion(.failure(error))
    }
  }

  private func configureAudioSession(isOnStage: Bool) throws {
    let session = AVAudioSession.sharedInstance()
    if isOnStage {
      // .allowBluetooth and .defaultToSpeaker are only valid with .playAndRecord.
      try session.setCategory(
        .playAndRecord,
        mode: .voiceChat,
        options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker]
      )
    } else {
      try session.setCategory(
        .playback,
        mode: .spokenAudio,
        options: [.allowBluetoothA2DP, .allowAirPlay]
      )
    }
    try session.setActive(true)
  }

  // MARK: - CXProviderDelegate

  func providerDidReset(_ provider: CXProvider) {
    activeCallUuid = nil
    DispatchQueue.main.async { [weak self] in
      self?.flutterApi.onOsLeaveRequested { _ in }
    }
  }

  func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
    activeCallUuid = nil
    DispatchQueue.main.async { [weak self] in
      self?.flutterApi.onOsLeaveRequested { _ in }
    }
    action.fulfill()
  }

  func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
    let muted = action.isMuted
    DispatchQueue.main.async { [weak self] in
      self?.flutterApi.onOsMuteToggled(isMuted: muted) { _ in }
    }
    action.fulfill()
  }

  @objc private func handleAudioInterruption(_ notification: Notification) {
    guard
      let userInfo = notification.userInfo,
      let rawType = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
      let type = AVAudioSession.InterruptionType(rawValue: rawType)
    else { return }

    switch type {
    case .began:
      DispatchQueue.main.async { [weak self] in
        self?.flutterApi.onAudioInterruptionChanged(interrupted: true) { _ in }
      }
    case .ended:
      DispatchQueue.main.async { [weak self] in
        self?.flutterApi.onAudioInterruptionChanged(interrupted: false) { _ in }
      }
    @unknown default:
      break
    }
  }
}
