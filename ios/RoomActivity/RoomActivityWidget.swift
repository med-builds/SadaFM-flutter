import ActivityKit
import SwiftUI
import WidgetKit

/// Native semantic roles mirrored from SadaTheme's Ocean & Coral color pairs.
/// The OS owns the surrounding surface, contrast, layout and presentation.
private enum RoomActivityTone {
  case ocean, coral, iris, neutral

  func ink(dark: Bool) -> Color {
    switch self {
    case .ocean: return color(dark ? 0x9aeaf5 : 0x005c66)
    case .coral: return color(dark ? 0xffb49f : 0xb54e3e)
    case .iris: return color(dark ? 0xd1bfff : 0x65549b)
    case .neutral: return .secondary
    }
  }

  func container(dark: Bool) -> Color {
    switch self {
    case .ocean: return color(dark ? 0x16434b : 0xd3f4f6)
    case .coral: return color(dark ? 0x66382e : 0xffe1d9)
    case .iris: return color(dark ? 0x413563 : 0xeeeaff)
    case .neutral: return .secondary.opacity(0.12)
    }
  }

  func onContainer(dark: Bool) -> Color {
    switch self {
    case .ocean: return color(dark ? 0xc0f1f6 : 0x004850)
    case .coral: return color(dark ? 0xffd9ce : 0x84342b)
    case .iris: return color(dark ? 0xf1e8ff : 0x4f387c)
    case .neutral: return .primary
    }
  }

  private func color(_ rgb: UInt32) -> Color {
    Color(red: Double((rgb >> 16) & 255) / 255,
          green: Double((rgb >> 8) & 255) / 255,
          blue: Double(rgb & 255) / 255)
  }
}

private struct RoomActivityPresentation {
  let phase: RoomActivityAttributes.ContentState.Phase
  let stale: Bool

  var label: LocalizedStringKey {
    if phase == .ended { return "Room ended" }
    if stale { return "Open room to refresh" }
    switch phase {
    case .listening: return "Listening"
    case .muted: return "Microphone muted"
    case .speaking: return "Microphone on"
    case .reconnecting: return "Reconnecting"
    case .stageInvite: return "Speaking invitation"
    case .microMic: return "Micro-Mic"
    case .yourTurn: return "Your turn"
    case .ended: return "Room ended"
    }
  }

  var symbol: String {
    if phase == .ended { return "checkmark" }
    if stale { return "arrow.triangle.2.circlepath" }
    switch phase {
    case .listening: return "waveform"
    case .muted: return "mic.slash"
    case .speaking: return "mic.fill"
    case .reconnecting: return "arrow.triangle.2.circlepath"
    case .stageInvite: return "hand.raised.fill"
    case .microMic: return "timer"
    case .yourTurn: return "gamecontroller.fill"
    case .ended: return "checkmark"
    }
  }

  var tone: RoomActivityTone {
    if stale || phase == .ended { return .neutral }
    switch phase {
    case .stageInvite, .microMic: return .coral
    case .yourTurn: return .iris
    case .reconnecting: return .neutral
    default: return .ocean
    }
  }
}

@main
struct RoomActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RoomActivityAttributes.self) { context in
      RoomActivityLockCard(context: context)
        .widgetURL(context.state.phase == .ended ? nil : context.attributes.url())
    } dynamicIsland: { context in
      let presentation = RoomActivityPresentation(phase: context.state.phase, stale: context.isStale)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          HStack(spacing: 6) {
            RoomActivityMark(presentation: presentation, island: true)
            Text("SadaFM").font(.subheadline.weight(.semibold))
          }
          .accessibilityElement(children: .combine)
        }
        DynamicIslandExpandedRegion(.trailing) {
          RoomActivityClock(context: context, island: true)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 8) {
            RoomActivityHeading(context: context, presentation: presentation, island: true)
            RoomActivityProgress(context: context, island: true)
            if context.state.phase != .ended {
              RoomActivityActions(context: context, presentation: presentation, island: true)
            }
          }
        }
      } compactLeading: {
        if !context.isStale, context.state.speakerName != nil,
           context.state.deadline == nil, context.state.microphoneOn == true {
          RoomMicrophoneSymbol(on: true)
            .frame(maxWidth: 28, maxHeight: 28)
        } else {
          RoomActivityMark(presentation: presentation, island: true, brandForVoice: true)
            .frame(maxWidth: 28, maxHeight: 28)
        }
      } compactTrailing: {
        let now = Date()
        if context.isStale || context.state.phase == .ended {
          EmptyView()
        } else if let deadline = context.state.deadline, deadline > now {
          ViewThatFits(in: .horizontal) {
            Text(timerInterval: now...deadline, countsDown: true)
              .monospacedDigit().font(.caption.weight(.semibold))
              .accessibilityHint("Time remaining")
            Image(systemName: "timer").accessibilityLabel("Time remaining")
          }
          .frame(maxWidth: 48)
          .foregroundStyle(presentation.tone.ink(dark: true))
        } else if let name = context.state.speakerName {
          Text(verbatim: name)
            .lineLimit(1)
            .truncationMode(.tail)
            .font(.caption.weight(.semibold))
            .frame(maxWidth: 56)
            .foregroundStyle(presentation.tone.ink(dark: true))
            .privacySensitive()
            .accessibilityLabel(Text("Speaking: \(name)"))
        } else if let mic = context.state.microphoneOn {
          RoomMicrophoneSymbol(on: mic)
        }
      } minimal: {
        RoomActivityMark(presentation: presentation, island: true)
          .frame(width: 28, height: 28)
      }
      .keylineTint(presentation.tone.ink(dark: true))
      .widgetURL(context.state.phase == .ended ? nil : context.attributes.url())
    }
  }
}

private struct RoomActivityLockCard: View {
  let context: ActivityViewContext<RoomActivityAttributes>
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    let presentation = RoomActivityPresentation(phase: context.state.phase, stale: context.isStale)
    let dark = colorScheme == .dark
    let toned = contrast != .increased && !dimmed
    VStack(alignment: .leading, spacing: 6) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) {
          RoomActivityMark(presentation: presentation, island: false)
          RoomActivityHeading(context: context, presentation: presentation, island: false)
          Spacer(minLength: 4)
          RoomActivityClock(context: context)
        }
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 10) {
            RoomActivityMark(presentation: presentation, island: false)
            RoomActivityHeading(context: context, presentation: presentation, island: false)
          }
          RoomActivityClock(context: context)
        }
      }
      RoomActivityProgress(context: context)
      if context.state.phase != .ended {
        RoomActivityActions(context: context, presentation: presentation, island: false)
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    // One meaningful tonal surface; no nested card or decorative color wash.
    .activityBackgroundTint(toned ? presentation.tone.container(dark: dark) : nil)
  }
}

private struct RoomActivityMark: View {
  let presentation: RoomActivityPresentation
  let island: Bool
  var brandForVoice = false
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    let dark = island || colorScheme == .dark
    let strongContrast = contrast == .increased || dimmed
    let voiceState = presentation.phase == .speaking || presentation.phase == .muted
    Image(systemName: brandForVoice && voiceState && !presentation.stale
          ? "waveform" : presentation.symbol)
      .font(.system(size: island ? 15 : 20, weight: .semibold))
      .foregroundStyle(strongContrast ? Color.primary :
        island ? presentation.tone.ink(dark: dark) : presentation.tone.onContainer(dark: dark))
      .accessibilityLabel(Text(presentation.label))
      .accessibilityHidden(!island)
  }
}

private struct RoomActivityHeading: View {
  let context: ActivityViewContext<RoomActivityAttributes>
  let presentation: RoomActivityPresentation
  let island: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      if !island {
        HStack(spacing: 5) {
          Text("SadaFM").font(.caption.weight(.medium)).foregroundStyle(.secondary)
          if !context.isStale && context.state.roleBadge == "host" {
            Label("Host", systemImage: "house.fill")
              .font(.caption2.weight(.semibold))
              .padding(.horizontal, 6).padding(.vertical, 3)
              .background(.secondary.opacity(0.13), in: Capsule())
          } else if !context.isStale && context.state.roleBadge == "moderator" {
            Label("Moderator", systemImage: "shield.fill")
              .font(.caption2.weight(.semibold))
              .padding(.horizontal, 6).padding(.vertical, 3)
              .background(.secondary.opacity(0.13), in: Capsule())
          }
        }
      }
      let speaker = !context.isStale && context.state.phase != .ended &&
        context.state.phase != .reconnecting ? context.state.speakerName : nil
      let voice = context.state.phase == .listening || context.state.phase == .muted ||
        context.state.phase == .speaking
      if let name = speaker, voice {
        Text("Speaking: \(name)")
          .font(.headline.weight(.semibold))
          .lineLimit(2)
          .privacySensitive()
        Text(presentation.label).font(.caption).foregroundStyle(.secondary)
      } else {
        Text(presentation.label).font(.headline.weight(.semibold))
        if let name = speaker {
          Label("Speaking: \(name)", systemImage: "waveform")
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .privacySensitive()
        }
      }
      if !context.isStale && context.state.phase != .ended &&
         context.state.phase != .reconnecting {
        HStack(spacing: 8) {
          if let language = context.state.language {
            Text(Locale.current.localizedString(forLanguageCode: language) ?? language.uppercased())
              .lineLimit(1)
          }
          if let count = context.state.participantCount {
            HStack(spacing: 3) {
              Image(systemName: "person.2.fill")
              Text(count, format: .number)
            }
            .accessibilityLabel(Text("Participants") + Text(": ") + Text(count, format: .number))
          }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .privacySensitive()
      }
      if !context.isStale,
         context.state.phase != .ended,
         context.state.phase != .muted, context.state.phase != .speaking,
         context.state.phase != .listening,
         let mic = context.state.microphoneOn {
        Label(mic ? "Microphone on" : "Microphone muted",
              systemImage: mic ? "mic.fill" : "mic.slash")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

private struct RoomMicrophoneSymbol: View {
  let on: Bool
  var body: some View {
    Image(systemName: on ? "mic.fill" : "mic.slash")
      .accessibilityLabel(on ? Text("Microphone on") : Text("Microphone muted"))
  }
}

private struct RoomActivityClock: View {
  let context: ActivityViewContext<RoomActivityAttributes>
  var island = false
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    let now = Date()
    if !context.isStale && context.state.phase != .ended && context.state.phase != .reconnecting {
      if let deadline = context.state.deadline {
        if deadline > now {
          let tone = RoomActivityPresentation(phase: context.state.phase, stale: false).tone
          let dark = island || colorScheme == .dark
          VStack(alignment: .trailing, spacing: 1) {
            Text(timerInterval: now...deadline, countsDown: true)
              .font((island ? Font.title2 : Font.title).weight(.bold))
              .monospacedDigit()
              .frame(maxWidth: 96)
            Text("Time remaining").font(.caption2)
          }
          .accessibilityElement(children: .combine)
          .foregroundStyle(contrast == .increased || dimmed ? Color.primary :
            island ? tone.ink(dark: dark) : tone.onContainer(dark: dark))
        }
      } else {
        Text(context.attributes.startedAt, style: .timer)
          .font(.title2.weight(.semibold))
          .monospacedDigit()
          .frame(maxWidth: 84)
          .accessibilityHint("Session duration")
      }
    }
  }
}

/// A real timer interval determines progress. Invitation deadlines without a
/// confirmed start remain a countdown only.
private struct RoomActivityProgress: View {
  let context: ActivityViewContext<RoomActivityAttributes>
  var island = false
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    if !context.isStale, context.state.phase != .ended,
       let start = context.state.timerStartedAt, let deadline = context.state.deadline,
       start < deadline, deadline > Date() {
      let tone = RoomActivityPresentation(phase: context.state.phase, stale: false).tone
      let dark = island || colorScheme == .dark
      ProgressView(timerInterval: start...deadline, countsDown: true) {
        EmptyView()
      } currentValueLabel: {
        EmptyView()
      }
      .progressViewStyle(.linear)
      .tint(contrast == .increased || dimmed ? Color.primary :
        island ? tone.ink(dark: dark) : tone.onContainer(dark: dark))
      .accessibilityHidden(true) // The adjacent native countdown gives the exact value.
    }
  }
}

private struct RoomActivityActions: View {
  let context: ActivityViewContext<RoomActivityAttributes>
  let presentation: RoomActivityPresentation
  let island: Bool
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  private var actionLabel: LocalizedStringKey {
    if presentation.stale { return "Open room" }
    switch presentation.phase {
    case .stageInvite: return "View invitation"
    case .microMic: return "Return to stage"
    case .yourTurn: return "Play now"
    default: return "Open room"
    }
  }

  private var actionTone: RoomActivityTone {
    if presentation.stale { return .ocean }
    switch presentation.phase {
    case .stageInvite, .microMic: return .coral
    case .yourTurn: return .iris
    default: return .ocean
    }
  }

  private var primary: some View {
    let dark = island || colorScheme == .dark
    let custom = contrast != .increased && !dimmed
    return Link(destination: context.attributes.url(
      turn: presentation.phase == .yourTurn && !presentation.stale)) {
      Label(actionLabel, systemImage: "arrow.up.forward")
        .frame(minHeight: 44, alignment: .leading)
        .foregroundStyle(custom ?
          island ? actionTone.ink(dark: dark) : actionTone.onContainer(dark: dark)
          : Color.primary)
    }
    .buttonStyle(.plain)
  }

  private var leave: some View {
    Link(destination: context.attributes.url(leave: true)) {
      Image(systemName: "rectangle.portrait.and.arrow.right")
        .font(.body.weight(.medium))
        .frame(width: 44, height: 44)
        .foregroundStyle(.secondary)
        .accessibilityLabel("Leave room")
    }
    .buttonStyle(.plain)
  }

  var body: some View {
    HStack(spacing: 8) {
      primary
      Spacer(minLength: 0)
      leave
    }
    .font(.subheadline.weight(.semibold))
  }
}
