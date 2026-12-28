import ActivityKit
import SwiftUI
import UIKit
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

  func hasSpeaker(_ state: RoomActivityAttributes.ContentState) -> Bool {
    !stale && phase != .ended && phase != .reconnecting && state.speakerName != nil
  }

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
          if presentation.hasSpeaker(context.state) {
            RoomActivitySpeakerPortrait(context: context, size: 44, island: true)
          } else {
            RoomActivityMark(presentation: presentation, island: true)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          RoomActivityStatusAccessory(context: context, island: true)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 4) {
            RoomActivityHeading(context: context, presentation: presentation)
            RoomActivityProgress(context: context, island: true)
            if context.state.phase != .ended {
              RoomActivityActions(context: context, presentation: presentation, island: true)
            }
          }
        }
      } compactLeading: {
        if !context.isStale, context.state.speakerName != nil,
           context.state.phase != .ended, context.state.phase != .reconnecting {
          RoomActivitySpeakerPortrait(context: context, size: 28, island: true)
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
        if !context.isStale, context.state.speakerName != nil,
           context.state.phase != .ended, context.state.phase != .reconnecting {
          RoomActivitySpeakerPortrait(context: context, size: 28, island: true)
        } else {
          RoomActivityMark(presentation: presentation, island: true)
            .frame(width: 28, height: 28)
        }
      }
      .keylineTint(presentation.tone.ink(dark: true))
      .widgetURL(context.state.phase == .ended ? nil : context.attributes.url())
    }
  }
}

/// A face is the voice's identity, not a decorative badge. The ring and
/// waveform only appear for confirmed, fresh speaking state.
private struct RoomActivitySpeakerPortrait: View {
  let context: ActivityViewContext<RoomActivityAttributes>
  let size: CGFloat
  var island = false
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    if !context.isStale, context.state.phase != .ended,
       context.state.phase != .reconnecting, let name = context.state.speakerName {
      let dark = island || scheme == .dark
      let tone = RoomActivityTone.ocean
      let ink = contrast == .increased || dimmed ? Color.primary : tone.ink(dark: dark)
      ZStack(alignment: .bottomTrailing) {
        Group {
          if let data = context.state.speakerPortrait, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
          } else {
            ZStack {
              Circle().fill(tone.container(dark: dark))
              Text(String(name.prefix(1)).uppercased())
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(tone.onContainer(dark: dark))
            }
          }
        }
        .frame(width: size - 6, height: size - 6)
        .clipShape(Circle())
        .padding(3)
        .overlay(Circle().strokeBorder(ink, lineWidth: 2))
        if size >= 40 {
          Image(systemName: "waveform")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(tone.onContainer(dark: dark))
            .frame(width: 20, height: 20)
            .background(tone.container(dark: dark), in: Circle())
            .overlay(Circle().strokeBorder(ink, lineWidth: 1))
        }
      }
      .frame(width: size, height: size)
      .privacySensitive()
      .accessibilityLabel(Text("Speaking: \(name)"))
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
          speakerOrMark(presentation)
          RoomActivityHeading(context: context, presentation: presentation)
          Spacer(minLength: 4)
          RoomActivityStatusAccessory(context: context)
        }
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 10) {
            speakerOrMark(presentation)
            RoomActivityHeading(context: context, presentation: presentation)
          }
          RoomActivityStatusAccessory(context: context)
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

  @ViewBuilder
  private func speakerOrMark(_ presentation: RoomActivityPresentation) -> some View {
    if !context.isStale, context.state.speakerName != nil,
       context.state.phase != .ended, context.state.phase != .reconnecting {
      RoomActivitySpeakerPortrait(context: context, size: 60)
        .accessibilityHidden(true)
    } else {
      RoomActivityMark(presentation: presentation, island: false)
    }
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

  var body: some View {
    let speaker = presentation.hasSpeaker(context.state) ? context.state.speakerName : nil
    let voice = context.state.phase == .listening || context.state.phase == .muted ||
      context.state.phase == .speaking
    VStack(alignment: .leading, spacing: 3) {
      if let name = speaker, voice {
        Text(verbatim: name)
          .font(.title2.weight(.semibold))
          .lineLimit(2)
          .privacySensitive()
        Text("Speaking")
          .font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
          .privacySensitive()
      } else {
        Text(presentation.label)
          .font(.headline.weight(.semibold))
          .lineLimit(2)
        if let name = speaker {
          Text(verbatim: name)
            .font(.subheadline)
            .lineLimit(1)
            .privacySensitive()
            .accessibilityLabel(Text("Speaking: \(name)"))
        }
      }
      // Aggregate context helps identify an idle room; don't repeat it while
      // an actual face or urgent personal task is the main information.
      if speaker == nil && voice && !context.isStale {
        HStack(spacing: 6) {
          if let language = context.state.language {
            Text(Locale.current.localizedString(forLanguageCode: language) ?? language.uppercased())
              .lineLimit(1)
          }
          if let count = context.state.participantCount {
            Label { Text(count, format: .number) } icon: { Image(systemName: "person.2.fill") }
              .accessibilityLabel(Text("Participants") + Text(": ") + Text(count, format: .number))
          }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .privacySensitive()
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

/// Only a confirmed task deadline earns the large timer. During ordinary
/// listening/speaking, show the user's own mic status without another label.
private struct RoomActivityStatusAccessory: View {
  let context: ActivityViewContext<RoomActivityAttributes>
  var island = false
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    let now = Date()
    if !context.isStale && context.state.phase != .ended && context.state.phase != .reconnecting {
      if let deadline = context.state.deadline, deadline > now {
        let tone = RoomActivityPresentation(phase: context.state.phase, stale: false).tone
        let dark = island || colorScheme == .dark
        VStack(alignment: .trailing, spacing: 3) {
          Text(timerInterval: now...deadline, countsDown: true)
            .font((island ? Font.title2 : Font.title).weight(.bold))
            .monospacedDigit()
            .frame(maxWidth: 96)
            .foregroundStyle(contrast == .increased || dimmed ? Color.primary :
              island ? tone.ink(dark: dark) : tone.onContainer(dark: dark))
            .accessibilityHint("Time remaining")
          if context.state.phase != .stageInvite, let mic = context.state.microphoneOn {
            RoomMicrophoneSymbol(on: mic)
              .font(.caption.weight(.medium))
              .foregroundStyle(.secondary)
          }
        }
      } else if context.state.phase != .listening,
                let mic = context.state.microphoneOn {
        RoomMicrophoneSymbol(on: mic)
          .font(.body.weight(.medium))
          .foregroundStyle(.secondary)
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
        .frame(minHeight: 44)
        .padding(.horizontal, 14)
        .foregroundStyle(custom ? (dark ? Color.black : Color.white) : Color.primary)
        .background(custom ? actionTone.ink(dark: dark) : Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
