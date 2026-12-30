import ActivityKit
import SwiftUI
import UIKit
import WidgetKit

/// Native semantic roles mirrored from SadaTheme's Ocean & Coral color pairs.
/// The OS owns the surrounding surface, contrast, layout and presentation.
private enum RoomActivityTone {
  case ocean, coral, iris, rose, periwinkle, amber, neutral

  func ink(dark: Bool) -> Color {
    switch self {
    case .ocean: return color(dark ? 0x9aeaf5 : 0x005c66)
    case .coral: return color(dark ? 0xffb49f : 0xb54e3e)
    case .iris: return color(dark ? 0xd1bfff : 0x65549b)
    case .rose: return color(dark ? 0xf8b3d0 : 0x934264)
    case .periwinkle: return color(dark ? 0xbac6ff : 0x485ba3)
    case .amber: return color(dark ? 0xfbc566 : 0x795400)
    case .neutral: return .secondary
    }
  }

  func container(dark: Bool) -> Color {
    switch self {
    case .ocean: return color(dark ? 0x16434b : 0xd3f4f6)
    case .coral: return color(dark ? 0x66382e : 0xffe1d9)
    case .iris: return color(dark ? 0x413563 : 0xeeeaff)
    case .rose: return color(dark ? 0x68304a : 0xffdae8)
    case .periwinkle: return color(dark ? 0x344682 : 0xdee4ff)
    case .amber: return color(dark ? 0x5b4000 : 0xffe1a5)
    case .neutral: return .secondary.opacity(0.12)
    }
  }

  func onContainer(dark: Bool) -> Color {
    switch self {
    case .ocean: return color(dark ? 0xc0f1f6 : 0x004850)
    case .coral: return color(dark ? 0xffd9ce : 0x84342b)
    case .iris: return color(dark ? 0xf1e8ff : 0x4f387c)
    case .rose: return color(dark ? 0xffdae8 : 0x42192d)
    case .periwinkle: return color(dark ? 0xdee4ff : 0x17285f)
    case .amber: return color(dark ? 0xffe1a5 : 0x3a2a00)
    case .neutral: return .primary
    }
  }

  private func color(_ rgb: UInt32) -> Color {
    Color(red: Double((rgb >> 16) & 255) / 255,
          green: Double((rgb >> 8) & 255) / 255,
          blue: Double(rgb & 255) / 255)
  }
}

/// Typed, local presentation metadata mirrors the app's SadaAccent mapping.
private enum RoomActivityGame: String {
  case quiz, wordClue, hotSeat, twoTruths, storyChain, poll

  var label: LocalizedStringKey {
    switch self {
    case .quiz: return "Quick quiz"
    case .wordClue: return "Word clue"
    case .hotSeat: return "Hot seat"
    case .twoTruths: return "Two Truths"
    case .storyChain: return "Story Chain"
    case .poll: return "Poll"
    }
  }

  var symbol: String {
    switch self {
    case .quiz: return "bolt.fill"
    case .wordClue: return "character.bubble.fill"
    case .hotSeat: return "flame.fill"
    case .twoTruths: return "theatermasks.fill"
    case .storyChain: return "book.fill"
    case .poll: return "chart.bar.fill"
    }
  }

  var tone: RoomActivityTone {
    switch self {
    case .quiz: return .iris
    case .wordClue: return .ocean
    case .hotSeat: return .coral
    case .twoTruths: return .rose
    case .storyChain: return .periwinkle
    case .poll: return .amber
    }
  }

  var responseAction: LocalizedStringKey {
    switch self {
    case .poll: return "Vote"
    case .wordClue: return "Guess"
    case .quiz, .twoTruths: return "Answer"
    case .hotSeat, .storyChain: return "Play now"
    }
  }
}

private struct RoomActivityPresentation {
  let phase: RoomActivityAttributes.ContentState.Phase
  let stale: Bool
  var kind: String? = nil
  var game: RoomActivityGame? { kind.flatMap(RoomActivityGame.init(rawValue:)) }

  var actionable: Bool { !stale && (phase == .yourTurn || phase == .activityResponse) }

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
    case .activityResponse: return responseAction
    case .ended: return "Room ended"
    }
  }

  var responseAction: LocalizedStringKey { game?.responseAction ?? "Open room" }

  var primaryAction: LocalizedStringKey {
    if stale { return "Open room" }
    switch phase {
    case .stageInvite: return "View invitation"
    case .microMic: return "Return to stage"
    case .yourTurn: return "Play now"
    case .activityResponse: return responseAction
    default: return "Open room"
    }
  }

  var actionTone: RoomActivityTone {
    stale || phase == .reconnecting || phase == .ended ? .ocean : tone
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
    case .yourTurn, .activityResponse: return game?.symbol ?? "gamecontroller.fill"
    case .ended: return "checkmark"
    }
  }

  var tone: RoomActivityTone {
    if stale || phase == .ended { return .neutral }
    switch phase {
    case .stageInvite, .microMic: return .coral
    case .yourTurn, .activityResponse: return game?.tone ?? .iris
    case .reconnecting: return .neutral
    default: return .ocean
    }
  }
}

@main
struct RoomActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RoomActivityAttributes.self) { context in
      let presentation = RoomActivityPresentation(phase: context.state.phase, stale: context.isStale, kind: context.state.activityKind)
      RoomActivityLockCard(context: context)
        .widgetURL(context.state.phase == .ended ? nil :
          context.attributes.url(turn: presentation.actionable, kind: context.state.activityKind))
    } dynamicIsland: { context in
      let presentation = RoomActivityPresentation(phase: context.state.phase, stale: context.isStale, kind: context.state.activityKind)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          if presentation.hasSpeaker(context.state) {
            RoomActivitySpeakerPortrait(context: context, size: 36, island: true)
          } else {
            RoomActivityMark(presentation: presentation, island: true)
          }
        }
        DynamicIslandExpandedRegion(.trailing) {
          RoomActivityStatusAccessory(context: context, island: true)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 3) {
            RoomActivityHeading(context: context, presentation: presentation, island: true)
            // The island already has an exact native countdown in its trailing
            // region. Keep room for full-size controls; the Lock Screen holds
            // the additional progress track.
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
        } else if presentation.actionable {
          Text(presentation.phase == .yourTurn ? "Your turn" : presentation.responseAction)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .frame(maxWidth: 64)
            .foregroundStyle(presentation.tone.ink(dark: true))
        } else if let name = context.state.speakerName {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 3) {
              Text(verbatim: name).lineLimit(1)
              if let level = context.state.speakerEnergy {
                RoomActivityVoiceMeter(energy: level, ink: presentation.tone.ink(dark: true), compact: true)
              }
            }
            Text(verbatim: name).lineLimit(1).truncationMode(.tail)
          }
          .font(.caption.weight(.semibold))
          .frame(maxWidth: 60)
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
      .widgetURL(context.state.phase == .ended ? nil :
        context.attributes.url(turn: presentation.actionable, kind: context.state.activityKind))
    }
  }
}

/// A radial level mark, not a fabricated recording. Each spoke grows from the
/// same confirmed level sample. The fixed symmetric envelope gives the ring
/// a recognizable voice identity; no random/persistent animation.
private struct RoomActivityVoiceRing: Shape {
  var energy: CGFloat
  let compact: Bool

  var animatableData: CGFloat {
    get { energy }
    set { energy = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let count = compact ? 24 : 44
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let radius = min(rect.width, rect.height) / 2
    let base = radius * 0.77
    let strength = CGFloat(min(4, max(1, energy))) / 4
    var path = Path()
    for index in 0..<count {
      let angle = Double(index) * 2 * Double.pi / Double(count) - Double.pi / 2
      let envelope = CGFloat(0.45 + 0.55 * abs(cos(angle * 3)))
      let end = base + (radius - base - 1) * (0.34 + 0.66 * strength * envelope)
      let x = CGFloat(cos(angle)), y = CGFloat(sin(angle))
      path.move(to: CGPoint(x: center.x + x * base, y: center.y + y * base))
      path.addLine(to: CGPoint(x: center.x + x * end, y: center.y + y * end))
    }
    return path
  }
}

/// Symmetric bars visualize the latest quantized level. The bars are
/// noninteractive and intentionally unavailable when the speaker is stale.
private struct RoomActivityVoiceMeter: View {
  let energy: Int
  let ink: Color
  let compact: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    let envelope: [CGFloat] = compact ? [0.28, 0.64, 1, 0.64, 0.28] :
      [0.24, 0.46, 0.3, 0.66, 0.42, 0.88, 0.6, 1, 0.6, 0.88, 0.42, 0.66, 0.3, 0.46, 0.24]
    let level = CGFloat(reduceMotion || dimmed ? 2 : min(4, max(1, energy))) / 4
    HStack(alignment: .center, spacing: compact ? 1.5 : 2.5) {
      ForEach(envelope.indices, id: \.self) { index in
        Capsule()
          .fill(ink.opacity(contrast == .increased || dimmed ? 1 : 0.58 + 0.42 * Double(envelope[index])))
          .frame(width: compact ? 2 : 3.5,
                 height: max(3, (compact ? 17 : 34) * envelope[index] * (0.34 + 0.66 * level)))
      }
    }
    .frame(height: compact ? 20 : 38)
    .accessibilityHidden(true)
    .privacySensitive()
    .animation(reduceMotion || dimmed ? nil :
      .spring(response: 0.42, dampingFraction: 0.82), value: level)
    .transaction { transaction in
      if reduceMotion || dimmed { transaction.animation = nil }
    }
  }
}

/// A face is the voice's identity, not a decorative badge. The ring and
/// waveform only appear for confirmed, fresh speaking state.
private struct RoomActivitySpeakerPortrait: View {
  let context: ActivityViewContext<RoomActivityAttributes>
  let size: CGFloat
  var island = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    if !context.isStale, context.state.phase != .ended,
       context.state.phase != .reconnecting, let name = context.state.speakerName {
      let dark = island || scheme == .dark
      let tone = RoomActivityPresentation(phase: context.state.phase, stale: false, kind: context.state.activityKind).tone
      let ink = contrast == .increased || dimmed ? Color.primary : tone.ink(dark: dark)
      let energy = reduceMotion || dimmed ? 2 : context.state.speakerEnergy ?? 2
      ZStack(alignment: .bottom) {
        ZStack {
          Group {
            if let data = context.state.speakerPortrait, let image = UIImage(data: data) {
              Image(uiImage: image).resizable().scaledToFill()
            } else {
              ZStack {
                Circle().fill(tone.container(dark: dark))
                Text(String(name.prefix(1)).uppercased())
                  .font(.system(size: size * 0.35, weight: .semibold))
                  .foregroundStyle(tone.onContainer(dark: dark))
              }
            }
          }
          .frame(width: size * 0.72, height: size * 0.72)
          .clipShape(Circle())
          RoomActivityVoiceRing(energy: CGFloat(energy), compact: size < 40)
            .stroke(ink, style: StrokeStyle(lineWidth: size < 40 ? 1 : 2, lineCap: .round))
            .accessibilityHidden(true)
            .animation(reduceMotion || dimmed ? nil :
              .spring(response: 0.42, dampingFraction: 0.82), value: energy)
        }
        if size >= 60, context.state.stageMic == true, !dynamicTypeSize.isAccessibilitySize {
          Label("Stage mic", systemImage: "mic.fill")
            .font(.caption2.weight(.semibold))
            .textCase(.uppercase)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(dark ? Color.black : Color.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .frame(maxWidth: size)
            .background(ink, in: Capsule())
            .accessibilityHidden(true)
        }
      }
      .frame(width: size, height: size)
      .privacySensitive()
      .accessibilityLabel(Text("Speaking: \(name)"))
      .transaction { transaction in
        if reduceMotion || dimmed { transaction.animation = nil }
      }
    }
  }
}

private struct RoomActivityLockCard: View {
  let context: ActivityViewContext<RoomActivityAttributes>
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    let presentation = RoomActivityPresentation(phase: context.state.phase, stale: context.isStale, kind: context.state.activityKind)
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
      RoomActivitySpeakerPortrait(context: context, size: 72)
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
    let symbol = brandForVoice && voiceState && !presentation.stale
      ? "waveform" : presentation.symbol
    Group {
      if presentation.actionable && !island {
        Image(systemName: symbol)
          .font(.system(size: 25, weight: .semibold))
          .foregroundStyle(strongContrast ? Color.primary : dark ? Color.black : Color.white)
          .frame(width: 48, height: 48)
          .background(strongContrast ? Color.secondary.opacity(0.12) :
            presentation.tone.ink(dark: dark),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
      } else {
        Image(systemName: symbol)
          .font(.system(size: island ? 15 : 20, weight: .semibold))
          .foregroundStyle(strongContrast ? Color.primary :
            island ? presentation.tone.ink(dark: dark) : presentation.tone.onContainer(dark: dark))
      }
    }
      .accessibilityLabel(Text(presentation.label))
      .accessibilityHidden(!island)
  }
}

private struct RoomActivityHeading: View {
  let context: ActivityViewContext<RoomActivityAttributes>
  let presentation: RoomActivityPresentation
  var island = false
  @Environment(\.colorScheme) private var scheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    let tone = presentation.tone
    let dark = island || scheme == .dark
    let custom = contrast != .increased && !dimmed
    let speaker = presentation.hasSpeaker(context.state) ? context.state.speakerName : nil
    let game = !context.isStale && context.state.phase != .ended
      ? presentation.game?.label : nil
    let voice = context.state.phase == .listening || context.state.phase == .muted ||
      context.state.phase == .speaking
    VStack(alignment: .leading, spacing: 3) {
      if let name = speaker, voice {
        Text(verbatim: name)
          .font((island ? Font.headline : Font.title2).weight(.bold))
          .foregroundStyle(custom ? (island ? tone.ink(dark: dark) : tone.onContainer(dark: dark)) : Color.primary)
          .lineLimit(island ? 1 : 2)
          .privacySensitive()
          .accessibilityLabel(island ? Text("Speaking: \(name)") : Text(verbatim: name))
        if !island {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 3) {
              Label("Speaking", systemImage: "waveform")
              Text("·")
              Text(game ?? "Live")
            }
            Label("Speaking", systemImage: "waveform")
          }
          .font(.caption.weight(.medium))
          .foregroundStyle(custom ? tone.onContainer(dark: dark) : Color.primary)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(custom ? tone.ink(dark: dark).opacity(0.13) : Color.secondary.opacity(0.12),
                      in: Capsule())
          .privacySensitive()
        }
      } else {
        Text(presentation.actionable ? game ?? presentation.label : presentation.label)
          .font(.headline.weight(.bold))
          .foregroundStyle(custom ? (island ? tone.ink(dark: dark) : tone.onContainer(dark: dark)) : Color.primary)
          .lineLimit(island ? 1 : 2)
          .accessibilityHint(context.state.phase == .yourTurn ? Text("Your turn") : Text(""))
          .privacySensitive(presentation.actionable && game != nil)
        if let name = speaker {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
              if context.state.phase == .yourTurn, game != nil {
                Text("Your turn")
                Text("·")
              }
              if presentation.actionable { Image(systemName: "waveform") }
              Text(verbatim: name)
            }
            Text(verbatim: name)
          }
          .font(.subheadline)
          .foregroundStyle(custom ? (island ? tone.ink(dark: dark) : tone.onContainer(dark: dark)) : Color.primary)
          .lineLimit(1)
          .privacySensitive()
          .accessibilityLabel(context.state.phase == .yourTurn
            ? Text("Your turn") + Text(", ") + Text("Speaking: \(name)")
            : Text("Speaking: \(name)"))
        } else if !island, context.state.phase == .yourTurn, game != nil {
          Text("Your turn").font(.caption).foregroundStyle(.secondary)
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
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.isLuminanceReduced) private var dimmed

  var body: some View {
    let now = Date()
    if !context.isStale && context.state.phase != .ended && context.state.phase != .reconnecting {
      if let deadline = context.state.deadline, deadline > now {
        let tone = RoomActivityPresentation(phase: context.state.phase, stale: false, kind: context.state.activityKind).tone
        let dark = island || colorScheme == .dark
        VStack(alignment: .trailing, spacing: 3) {
          Text(timerInterval: now...deadline, countsDown: true)
            .font((island ? Font.title2 : Font.title).weight(.bold))
            .monospacedDigit()
            .frame(maxWidth: 96)
            .foregroundStyle(contrast == .increased || dimmed ? Color.primary :
              island ? tone.ink(dark: dark) : tone.onContainer(dark: dark))
            .accessibilityHint("Time remaining")
          if !island, context.state.phase != .stageInvite, let mic = context.state.microphoneOn {
            RoomMicrophoneSymbol(on: mic)
              .font(.caption.weight(.medium))
              .foregroundStyle(.secondary)
          }
        }
      } else {
        let tone = RoomActivityPresentation(phase: context.state.phase, stale: context.isStale, kind: context.state.activityKind).tone
        let ink = contrast == .increased || dimmed ? Color.primary :
          tone.ink(dark: island || colorScheme == .dark)
        VStack(alignment: .trailing, spacing: 3) {
          if !dynamicTypeSize.isAccessibilitySize, context.state.speakerName != nil,
             let level = context.state.speakerEnergy {
            RoomActivityVoiceMeter(energy: level, ink: ink, compact: island)
          }
          if context.state.phase != .listening, let mic = context.state.microphoneOn {
            RoomMicrophoneSymbol(on: mic)
              .font(.caption.weight(.medium))
              .foregroundStyle(.secondary)
          }
        }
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
      let tone = RoomActivityPresentation(phase: context.state.phase, stale: false, kind: context.state.activityKind).tone
      let dark = island || colorScheme == .dark
      ProgressView(timerInterval: start...deadline, countsDown: true) {
        EmptyView()
      } currentValueLabel: {
        EmptyView()
      }
      .progressViewStyle(.linear)
      .scaleEffect(x: 1, y: 1.4, anchor: .center)
      .padding(.vertical, 3)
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

  private var primary: some View {
    let dark = island || colorScheme == .dark
    let custom = contrast != .increased && !dimmed
    return Link(destination: context.attributes.url(
      turn: presentation.actionable,
      kind: presentation.actionable ? context.state.activityKind : nil)) {
      Label(presentation.primaryAction, systemImage: "arrow.up.forward")
        .frame(minHeight: 44)
        .padding(.horizontal, 14)
        .foregroundStyle(custom ? (dark ? Color.black : Color.white) : Color.primary)
        .background(custom ? presentation.actionTone.ink(dark: dark) : Color.secondary.opacity(0.12),
                    in: Capsule())
    }
    .buttonStyle(.plain)
  }

  private var leave: some View {
    let dark = island || colorScheme == .dark
    let custom = contrast != .increased && !dimmed
    return Link(destination: context.attributes.url(leave: true)) {
      Image(systemName: "rectangle.portrait.and.arrow.right")
        .font(.body.weight(.medium))
        .frame(width: 44, height: 44)
        .foregroundStyle(custom ? presentation.actionTone.ink(dark: dark) : Color.primary)
        .background(custom ? presentation.actionTone.ink(dark: dark).opacity(0.13) : Color.secondary.opacity(0.12),
                    in: Circle())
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
