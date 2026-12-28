import ActivityKit
import Flutter
import UIKit

@available(iOS 16.2, *)
@MainActor
final class RoomActivityCoordinator {
  private var activity: Activity<RoomActivityAttributes>?
  private var lastToken: String?
  private var work: Task<Void, Never>?

  init(messenger: FlutterBinaryMessenger) {
    // A cold process must not restore a room that no longer has live audio.
    work = Task {
      for old in Activity<RoomActivityAttributes>.activities {
        await old.end(nil, dismissalPolicy: .immediate)
      }
    }
    let channel = FlutterMethodChannel(name: "sadafm/room_live_activity",
                                       binaryMessenger: messenger)
    channel.setMethodCallHandler { [self] call, result in
      let previous = work
      work = Task { @MainActor in
        await previous?.value
        switch call.method {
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
          await sync(token: token, startedAt: start, phase: phase,
                     microphoneOn: mic, deadline: deadline)
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func end() async {
    lastToken = nil
    if let current = activity {
      activity = nil
      await current.end(nil, dismissalPolicy: .immediate)
    }
  }

  private func sync(token: String, startedAt: Date,
                    phase: RoomActivityAttributes.ContentState.Phase,
                    microphoneOn: Bool, deadline: Date?) async {
    if lastToken != token { await end() }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else {
      await end()
      return
    }
    let now = Date()
    // Local ActivityKit cannot prove a killed process still has audio.
    // Show a neutral stale state after a bounded validity period, and
    // earlier when a server-provided invitation/turn expires.
    let stale = min(deadline ?? .distantFuture, now.addingTimeInterval(900))
    let state = RoomActivityAttributes.ContentState(
      phase: phase, microphoneOn: microphoneOn, deadline: deadline)
    let content = ActivityContent(state: state, staleDate: stale)
    if let current = activity {
      guard current.activityState != .dismissed, current.activityState != .ended else {
        return // Never recreate an activity the user dismissed.
      }
      await current.update(content)
      return
    }
    guard lastToken != token, UIApplication.shared.applicationState == .active else {
      return
    }
    do {
      activity = try Activity.request(
        attributes: RoomActivityAttributes(token: token, startedAt: startedAt),
        content: content, pushType: nil)
      lastToken = token
    } catch {
      // System permissions, capacity or background rules must not affect audio.
    }
  }
}
