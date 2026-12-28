import ActivityKit
import Foundation

/// Shared with the extension; only the opaque, ephemeral session token is
/// exported as identity; the dynamic state may include aggregate context and
/// one transient speaking display name and bounded portrait. No room titles, user IDs or messages.
@available(iOS 16.2, *)
struct RoomActivityAttributes: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    enum Phase: String, Codable {
      case listening, muted, speaking, reconnecting, stageInvite, microMic, yourTurn, activityResponse, ended
    }
    let phase: Phase
    let microphoneOn: Bool?
    let deadline: Date?
    let timerStartedAt: Date?
    let roleBadge: String?
    let language: String?
    let participantCount: Int?
    let speakerName: String?
    // Bounded JPEG supplied by the app; the extension never fetches images.
    let speakerPortrait: Data?
    let speakerEnergy: Int?
    let activityKind: String?
    let stageMic: Bool?
  }

  let token: String
  let startedAt: Date

  func url(leave: Bool = false, turn: Bool = false, kind: String? = nil) -> URL {
    // token is validated by the app before the activity is created.
    var components = URLComponents(string: "sadafm-live://room/active-room")!
    var items = [URLQueryItem(name: "session", value: token)]
    if leave { items.append(URLQueryItem(name: "action", value: "leave")) }
    else if turn {
      items.append(URLQueryItem(name: "action", value: kind == nil ? "turn" : "activity"))
      if let kind { items.append(URLQueryItem(name: "kind", value: kind)) }
    }
    components.queryItems = items
    return components.url!
  }
}
