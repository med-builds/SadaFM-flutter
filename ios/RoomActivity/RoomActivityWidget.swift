import ActivityKit
import SwiftUI
import WidgetKit

@main
struct RoomActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RoomActivityAttributes.self) { context in
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Label("SadaFM", systemImage: "waveform")
            .font(.headline)
          Spacer()
          RoomActivityClock(context: context)
            .monospacedDigit()
            .font(.headline)
        }
        RoomActivityDetails(context: context)
        HStack(spacing: 12) {
          Link(destination: context.attributes.url()) {
            Text("Open room").frame(maxWidth: .infinity, minHeight: 44)
          }
          .buttonStyle(.borderedProminent)
          Link(destination: context.attributes.url(leave: true)) {
            Text("Leave room").frame(minHeight: 44)
          }
          .buttonStyle(.bordered)
        }
        .font(.subheadline.weight(.semibold))
      }
      .padding(16)
      .widgetURL(context.attributes.url())
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Label("SadaFM", systemImage: "waveform")
            .font(.headline)
        }
        DynamicIslandExpandedRegion(.trailing) {
          RoomActivityClock(context: context)
            .monospacedDigit()
            .font(.headline)
        }
        DynamicIslandExpandedRegion(.bottom) {
          VStack(alignment: .leading, spacing: 8) {
            RoomActivityDetails(context: context)
            HStack {
              Link("Open room", destination: context.attributes.url())
                .frame(maxWidth: .infinity, minHeight: 44)
              Link("Leave room", destination: context.attributes.url(leave: true))
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .font(.subheadline.weight(.semibold))
          }
        }
      } compactLeading: {
        Image(systemName: "waveform").accessibilityLabel("SadaFM")
      } compactTrailing: {
        if context.isStale {
          Image(systemName: "arrow.triangle.2.circlepath").accessibilityLabel("Open room to refresh")
        } else if let deadline = context.state.deadline, deadline > Date() {
          Text(timerInterval: Date()...deadline, countsDown: true)
            .monospacedDigit().frame(maxWidth: 48)
            .accessibilityLabel("Time remaining")
        } else {
          RoomMicrophoneSymbol(on: context.state.microphoneOn)
        }
      } minimal: {
        Image(systemName: "waveform").accessibilityLabel("SadaFM")
      }
      .widgetURL(context.attributes.url())
    }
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
  var body: some View {
    if context.isStale {
      Image(systemName: "arrow.triangle.2.circlepath").accessibilityLabel("Open room to refresh")
    } else if let deadline = context.state.deadline {
      if deadline > Date() {
        Text(timerInterval: Date()...deadline, countsDown: true)
          .frame(maxWidth: 72)
          .accessibilityLabel("Time remaining")
      } else {
        Text("Open room")
      }
    } else if context.state.phase != .reconnecting {
      Text(context.attributes.startedAt, style: .timer)
        .frame(maxWidth: 72)
        .accessibilityLabel("Session duration")
    }
  }
}

private struct RoomActivityDetails: View {
  let context: ActivityViewContext<RoomActivityAttributes>

  private var phaseLabel: LocalizedStringKey {
    switch context.state.phase {
    case .listening: return "Listening"
    case .muted: return "Microphone muted"
    case .speaking: return "Microphone on"
    case .reconnecting: return "Reconnecting"
    case .stageInvite: return "Speaking invitation"
    case .microMic: return "Micro-Mic"
    case .yourTurn: return "Your turn"
    }
  }

  var body: some View {
    if context.isStale {
      Text("Open room to refresh").font(.subheadline)
    } else {
      HStack {
        Text(phaseLabel).font(.subheadline)
        Spacer()
        RoomMicrophoneSymbol(on: context.state.microphoneOn)
      }
    }
  }
}
