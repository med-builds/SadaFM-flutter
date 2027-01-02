import AVFoundation
import CallKit
import Foundation
import MediaPlayer

/// Manages iOS AVAudioSession, lock-screen Now Playing info, CallKit lock-screen
/// mute/leave controls, and OS call interruptions for SadaFM live voice rooms.
final class IosRoomAudioController: NSObject, RoomAudioHostApi, CXProviderDelegate {
    private let flutterApi: RoomAudioFlutterApi
    private let callController = CXCallController()
    private let provider: CXProvider
    private var activeCallUuid: UUID?
    private var activeRoomId: String?
    private var lastReportedMute: Bool?
    private var isSyncingMuteFromFlutter = false
    private var interruptionObserver: NSObjectProtocol?

    init(flutterApi: RoomAudioFlutterApi) {
        self.flutterApi = flutterApi
        let configuration: CXProviderConfiguration
        if #available(iOS 14.0, *) {
            configuration = CXProviderConfiguration()
        } else {
            configuration = CXProviderConfiguration(localizedName: "SadaFM")
        }
        configuration.supportsVideo = false
        configuration.maximumCallGroups = 1
        configuration.maximumCallsPerCallGroup = 1
        configuration.supportedHandleTypes = [.generic]
        self.provider = CXProvider(configuration: configuration)
        super.init()
        self.provider.setDelegate(self, queue: .main)
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            self?.handleInterruption(notification)
        }
    }

    deinit {
        if let observer = interruptionObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        provider.invalidate()
    }

    func startRoomAudio(
        roomId: String,
        roomTitle: String,
        isOnStage: Bool,
        isMuted: Bool,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        configureSession(roomTitle: roomTitle, isOnStage: isOnStage, isMuted: isMuted) { [weak self] result in
            guard let self = self else {
                completion(result)
                return
            }
            if case .success = result {
                self.startOrUpdateCall(roomId: roomId, roomTitle: roomTitle, isMuted: isMuted)
            }
            completion(result)
        }
    }

    func updateRoomAudio(
        roomTitle: String,
        isOnStage: Bool,
        isMuted: Bool,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        configureSession(roomTitle: roomTitle, isOnStage: isOnStage, isMuted: isMuted) { [weak self] result in
            guard let self = self else {
                completion(result)
                return
            }
            if case .success = result, let uuid = self.activeCallUuid {
                let update = self.buildCallUpdate(roomTitle: roomTitle)
                self.provider.reportCall(with: uuid, updated: update)
                self.syncMuteStateToCallKit(uuid: uuid, isMuted: isMuted)
            }
            completion(result)
        }
    }

    func stopRoomAudio(completion: @escaping (Result<Void, Error>) -> Void) {
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        if let uuid = activeCallUuid {
            activeCallUuid = nil
            activeRoomId = nil
            lastReportedMute = nil
            isSyncingMuteFromFlutter = false
            provider.reportCall(with: uuid, endedAt: Date(), reason: .remoteEnded)
        }
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            completion(.success(()))
        } catch {
            completion(.failure(error))
        }
    }

    func setSpeakerphone(enabled: Bool, completion: @escaping (Result<Void, Error>) -> Void) {
        do {
            try AVAudioSession.sharedInstance().overrideOutputAudioPort(enabled ? .speaker : .none)
            completion(.success(()))
        } catch {
            completion(.failure(error))
        }
    }

    // MARK: - CXProviderDelegate

    func providerDidReset(_ provider: CXProvider) {
        let hadActiveCall = activeCallUuid != nil
        activeCallUuid = nil
        activeRoomId = nil
        lastReportedMute = nil
        isSyncingMuteFromFlutter = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        if hadActiveCall {
            flutterApi.onOsLeaveRequested { _ in }
        }
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        let shouldNotifyFlutter = !isSyncingMuteFromFlutter && lastReportedMute != action.isMuted
        isSyncingMuteFromFlutter = false
        lastReportedMute = action.isMuted
        if shouldNotifyFlutter {
            flutterApi.onOsMuteToggled(isMuted: action.isMuted) { _ in }
        }
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        let isTrackedCall = action.callUUID == activeCallUuid
        if isTrackedCall {
            activeCallUuid = nil
            activeRoomId = nil
            lastReportedMute = nil
            isSyncingMuteFromFlutter = false
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            flutterApi.onOsLeaveRequested { _ in }
        }
        action.fulfill()
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        flutterApi.onAudioInterruptionChanged(interrupted: false) { _ in }
    }

    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        flutterApi.onAudioInterruptionChanged(interrupted: true) { _ in }
    }

    // MARK: - Helpers

    private func startOrUpdateCall(roomId: String, roomTitle: String, isMuted: Bool) {
        if let existingUuid = activeCallUuid, activeRoomId == roomId {
            provider.reportCall(with: existingUuid, updated: buildCallUpdate(roomTitle: roomTitle))
            syncMuteStateToCallKit(uuid: existingUuid, isMuted: isMuted)
            return
        }
        if let existingUuid = activeCallUuid {
            provider.reportCall(with: existingUuid, endedAt: Date(), reason: .remoteEnded)
        }
        let uuid = UUID()
        activeCallUuid = uuid
        activeRoomId = roomId
        lastReportedMute = isMuted
        let handle = CXHandle(type: .generic, value: roomId)
        let startAction = CXStartCallAction(call: uuid, handle: handle)
        startAction.isVideo = false
        let transaction = CXTransaction(action: startAction)
        callController.request(transaction) { [weak self] error in
            guard let self = self else { return }
            if error != nil {
                DispatchQueue.main.async {
                    if self.activeCallUuid == uuid {
                        self.activeCallUuid = nil
                        self.activeRoomId = nil
                        self.lastReportedMute = nil
                    }
                }
                return
            }
            DispatchQueue.main.async {
                self.provider.reportCall(with: uuid, updated: self.buildCallUpdate(roomTitle: roomTitle))
                self.provider.reportOutgoingCall(with: uuid, connectedAt: Date())
                if isMuted {
                    self.syncMuteStateToCallKit(uuid: uuid, isMuted: true)
                }
            }
        }
    }

    private func syncMuteStateToCallKit(uuid: UUID, isMuted: Bool) {
        guard lastReportedMute != isMuted else { return }
        lastReportedMute = isMuted
        isSyncingMuteFromFlutter = true
        let muteAction = CXSetMutedCallAction(call: uuid, muted: isMuted)
        let transaction = CXTransaction(action: muteAction)
        callController.request(transaction) { [weak self] error in
            if error != nil {
                DispatchQueue.main.async {
                    self?.isSyncingMuteFromFlutter = false
                }
            }
        }
    }

    private func buildCallUpdate(roomTitle: String) -> CXCallUpdate {
        let update = CXCallUpdate()
        update.localizedCallerName = roomTitle
        update.hasVideo = false
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
        return update
    }

    private func configureSession(
        roomTitle: String,
        isOnStage: Bool,
        isMuted: Bool,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        do {
            let session = AVAudioSession.sharedInstance()
            if isOnStage {
                try session.setCategory(
                    .playAndRecord,
                    mode: .voiceChat,
                    options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker]
                )
            } else {
                try session.setCategory(.playback, mode: .spokenAudio, options: [.allowBluetoothA2DP])
            }
            try session.setActive(true)
            MPNowPlayingInfoCenter.default().nowPlayingInfo = [
                MPMediaItemPropertyTitle: roomTitle,
                MPMediaItemPropertyArtist: isOnStage ? (isMuted ? "SadaFM · Muted" : "SadaFM · Speaking") : "SadaFM · Listening",
            ]
            completion(.success(()))
        } catch {
            completion(.failure(error))
        }
    }

    private func handleInterruption(_ notification: Notification) {
        guard let info = notification.userInfo,
              let rawType = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: rawType) else {
            return
        }
        switch type {
        case .began:
            flutterApi.onAudioInterruptionChanged(interrupted: true) { _ in }
        case .ended:
            flutterApi.onAudioInterruptionChanged(interrupted: false) { _ in }
        @unknown default:
            break
        }
    }
}
