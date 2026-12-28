import ActivityKit
import Foundation

/// Shared with the extension; only the opaque, ephemeral session token is
/// exported. No room titles, user identities, media tokens or messages.
@available(iOS 16.2, *)
struct RoomActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    enum Phase: String, Codable {
      case listening, muted, speaking, reconnecting, stageInvite, microMic, yourTurn
    }
    let phase: Phase
    let microphoneOn: Bool
    let deadline: Date?
  }

  let token: String
  let startedAt: Date

  func url(leave: Bool = false) -> URL {
    // token is validated by the app before the activity is created.
    URL(string: "sadafm-live://room/active-room?session=\(token)\(leave ? "&action=leave" : "")")!
  }
}
