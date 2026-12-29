import ActivityKit
import Flutter
import UIKit

@available(iOS 16.2, *)
@MainActor
final class RoomActivityCoordinator {
  private var activity: Activity<RoomActivityAttributes>?
  private var lastToken: String?
  private var work: Task<Void, Never>?
  private var tokenObserver: Task<Void, Never>?
  private var stateObserver: Task<Void, Never>?
  private let channel: FlutterMethodChannel
  // Foundation handles eviction; repeated level updates reuse the same JPEG.
  private let portraits: NSCache<NSData, NSData> = {
    let cache = NSCache<NSData, NSData>()
    cache.countLimit = 12
    cache.totalCostLimit = 512 * 1024
    return cache
  }()

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "sadafm/room_live_activity",
                                   binaryMessenger: messenger)
    // A cold process must not restore a room that no longer has live audio.
    work = Task {
      for old in Activity<RoomActivityAttributes>.activities {
        await old.end(nil, dismissalPolicy: .immediate)
      }
    }
    channel.setMethodCallHandler { [self] call, result in
      let previous = work
      work = Task { @MainActor in
        await previous?.value
        switch call.method {
        #if DEBUG && targetEnvironment(simulator)
        case "fixtureState":
          guard ProcessInfo.processInfo.arguments.contains("--sadafm-native-fixture") else {
            result(FlutterMethodNotImplemented)
            return
          }
          let activities = Activity<RoomActivityAttributes>.activities.filter {
            $0.activityState != .ended && $0.activityState != .dismissed
          }
          let current = activities.first
          let state = current?.content.state
          result([
            "count": activities.count,
            "phase": state?.phase.rawValue ?? "",
            "kind": state?.activityKind ?? "",
            "hasPortrait": state?.speakerPortrait != nil,
            "speaker": state?.speakerName ?? "",
            "hasDeadline": state?.deadline != nil,
            "stageMic": state?.stageMic == true,
            "active": current?.activityState == .active,
          ] as [String: Any])
        #endif
        case "end":
          await end()
          result(nil)
        case "sync":
          guard let values = call.arguments as? [String: Any],
                let token = values["token"] as? String,
                token.range(of: "\\A[0-9a-f]{32}\\z", options: .regularExpression) != nil,
                let started = values["startedAt"] as? NSNumber,
                let rawPhase = values["phase"] as? String,
                let phase = RoomActivityAttributes.ContentState.Phase(rawValue: rawPhase),
                phase != .ended,
                let mic = values["microphoneOn"] as? Bool else {
            result(FlutterError(code: "invalid_activity", message: nil, details: nil))
            return
          }
          let start = Date(timeIntervalSince1970: started.doubleValue / 1000)
          let deadline = (values["deadline"] as? NSNumber).map {
            Date(timeIntervalSince1970: $0.doubleValue / 1000)
          }
          guard start.timeIntervalSince1970 > 0, start <= Date().addingTimeInterval(60),
                deadline.map({ $0.timeIntervalSince1970 > 0 &&
                  $0 <= Date().addingTimeInterval(86_400) }) ?? true else {
            result(FlutterError(code: "invalid_activity", message: nil, details: nil))
            return
          }
          let language: String? = (values["language"] as? String).flatMap {
            $0.range(of: "\\A[a-z]{2,3}\\z", options: .regularExpression) == nil ? nil : $0
          }
          let count: Int? = (values["participantCount"] as? Int).flatMap {
            (1...10_000).contains($0) ? $0 : nil
          }
          let timerStart: Date? = (values["timerStartedAt"] as? NSNumber).flatMap {
            let time = Date(timeIntervalSince1970: $0.doubleValue / 1000)
            return time.timeIntervalSince1970 > 0 && time <= Date() &&
              deadline.map({ time < $0 }) == true ? time : nil
          }
          let role: String? = (values["roleBadge"] as? String).flatMap {
            ["host", "moderator"].contains($0) ? $0 : nil
          }
          let speakerExpiry = (values["speakerExpiresAt"] as? NSNumber).map {
            Date(timeIntervalSince1970: $0.doubleValue / 1000)
          }
          let speakerName = (values["speakerName"] as? String).flatMap { name -> String? in
            guard !name.isEmpty, name.unicodeScalars.count <= 48,
                  name.rangeOfCharacter(from: .controlCharacters) == nil,
                  phase != .reconnecting,
                  let expiry = speakerExpiry, expiry > Date(),
                  expiry <= Date().addingTimeInterval(60) else { return nil }
            return name
          }
          let portrait = speakerName == nil ? nil :
            (values["speakerPortrait"] as? FlutterStandardTypedData)?.data
          let energy: Int? = (values["speakerEnergy"] as? Int).flatMap {
            speakerName != nil && (1...4).contains($0) ? $0 : nil
          }
          let kind: String? = (values["activityKind"] as? String).flatMap {
            ["quiz", "wordClue", "hotSeat", "twoTruths", "storyChain", "poll"].contains($0) &&
              (phase == .yourTurn || phase == .activityResponse || (speakerName != nil &&
                [.listening, .muted, .speaking].contains(phase))) ? $0 : nil
          }
          let actionExpiry: Date? = (values["actionExpiresAt"] as? NSNumber).flatMap {
            let time = Date(timeIntervalSince1970: $0.doubleValue / 1000)
            guard phase != .activityResponse ||
              ["quiz", "wordClue", "twoTruths", "poll"].contains(kind ?? "") else { return nil }
            return time > Date() && time <= Date().addingTimeInterval(60) ? time : nil
          }
          let stageMic = phase == .microMic && mic && speakerName != nil &&
            (values["stageMic"] as? Bool) == true
          await sync(token: token, startedAt: start, phase: phase,
                     microphoneOn: mic, deadline: deadline, timerStartedAt: timerStart,
                     roleBadge: role, language: language,
                     participantCount: count, speakerName: speakerName, speakerExpiry: speakerExpiry,
                     speakerPortrait: portrait, speakerEnergy: energy, activityKind: kind, actionExpiry: actionExpiry, stageMic: stageMic, allowRemote: values["allowRemote"] as? Bool == true)
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func end() async {
    lastToken = nil
    portraits.removeAllObjects()
    tokenObserver?.cancel()
    tokenObserver = nil
    stateObserver?.cancel()
    stateObserver = nil
    if let current = activity {
      activity = nil
      await current.end(nil, dismissalPolicy: .immediate)
    }
  }

  // ActivityKit allows at most 4 KB of dynamic data. A single tiny portrait
  // leaves headroom for the state, JSON/base64 encoding, and localization.
  private func compactPortrait(_ data: Data?) -> Data? {
    guard let data, data.count <= 40 * 1024 else { return nil }
    let key = data as NSData
    if let cached = portraits.object(forKey: key) { return cached as Data }
    guard let image = UIImage(data: data),
          image.size.width == 96, image.size.height == 96 else { return nil }
    for side in [72.0, 56.0, 40.0] {
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      format.opaque = true
      let size = CGSize(width: CGFloat(side), height: CGFloat(side))
      let thumbnail = UIGraphicsImageRenderer(size: size, format: format).image { _ in
        UIColor.white.setFill()
        UIRectFill(CGRect(origin: .zero, size: size))
        image.draw(in: CGRect(origin: .zero, size: size))
      }
      for quality in [0.75, 0.5, 0.32] {
        if let jpeg = thumbnail.jpegData(compressionQuality: CGFloat(quality)),
           jpeg.count <= 1_600 {
          portraits.setObject(jpeg as NSData, forKey: key, cost: data.count + jpeg.count)
          return jpeg
        }
      }
    }
    return nil
  }

  private func sync(token: String, startedAt: Date,
                    phase: RoomActivityAttributes.ContentState.Phase,
                    microphoneOn: Bool, deadline: Date?, timerStartedAt: Date?,
                    roleBadge: String?, language: String?,
                    participantCount: Int?, speakerName: String?, speakerExpiry: Date?,
                    speakerPortrait: Data?, speakerEnergy: Int?, activityKind: String?, actionExpiry: Date?, stageMic: Bool,
                    allowRemote: Bool) async {
    if lastToken != token { await end() }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      await end()
      return
    }
    let now = Date()
    // Local ActivityKit cannot prove a killed process still has audio.
    // Show a neutral stale state after a bounded validity period, and
    // earlier when a server-provided invitation/turn expires.
    let stale = min(deadline ?? .distantFuture, now.addingTimeInterval(900),
                    speakerName == nil ? .distantFuture : speakerExpiry ?? now,
                    phase == .yourTurn || phase == .activityResponse ? actionExpiry ?? now : .distantFuture)
    let state = RoomActivityAttributes.ContentState(
      phase: phase, microphoneOn: microphoneOn, deadline: deadline,
      timerStartedAt: timerStartedAt, roleBadge: roleBadge,
      language: language, participantCount: participantCount, speakerName: speakerName, speakerPortrait: compactPortrait(speakerPortrait), speakerEnergy: speakerEnergy,
      activityKind: activityKind, stageMic: stageMic ? true : nil)
    let content = ActivityContent(state: state, staleDate: stale)
    if let current = activity {
      guard current.activityState != .dismissed, current.activityState != .ended else {
        return // Never recreate an activity the user dismissed.
      }
      if !allowRemote {
        tokenObserver?.cancel()
        tokenObserver = nil
      }
      await current.update(content)
      return
    }
    guard lastToken != token, UIApplication.shared.applicationState == .active else {
      return
    }
    do {
      let attributes = RoomActivityAttributes(token: token, startedAt: startedAt)
      let current: Activity<RoomActivityAttributes>
      if allowRemote {
        do {
          current = try Activity.request(attributes: attributes, content: content, pushType: .token)
        } catch {
          // A missing APNs capability must not remove the local activity.
          current = try Activity.request(attributes: attributes, content: content, pushType: nil)
        }
      } else {
        current = try Activity.request(attributes: attributes, content: content, pushType: nil)
      }
      activity = current
      lastToken = token
      observe(current, token: token, allowRemote: allowRemote)
    } catch {
      // System permissions, capacity or background rules must not affect audio.
    }
  }

  private func observe(_ current: Activity<RoomActivityAttributes>,
                       token: String, allowRemote: Bool) {
    if allowRemote {
      tokenObserver = Task { @MainActor [weak self] in
        if let data = current.pushToken {
          self?.emitPushToken(data, activityToken: token)
        }
        for await data in current.pushTokenUpdates {
          if Task.isCancelled { return }
          self?.emitPushToken(data, activityToken: token)
        }
      }
    }
    stateObserver = Task { @MainActor [weak self] in
      for await state in current.activityStateUpdates {
        guard !Task.isCancelled, let self, self.lastToken == token else { return }
        if state == .ended || state == .dismissed {
          self.tokenObserver?.cancel()
          self.tokenObserver = nil
          // Ending a system card does not leave a voice room. Only revoke
          // its optional remote delivery binding; LiveKit owns audio.
          self.channel.invokeMethod("activityEnded", arguments: ["token": token])
          return
        }
      }
    }
  }

  private func emitPushToken(_ data: Data, activityToken: String) {
    guard lastToken == activityToken, !Task.isCancelled, !data.isEmpty else { return }
    let hex = data.map { String(format: "%02x", $0) }.joined()
    channel.invokeMethod("pushToken",
      arguments: ["token": activityToken, "pushToken": hex])
  }
}
