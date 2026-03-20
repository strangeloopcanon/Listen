import AppKit
import ListenMacCore
import ServiceManagement
import SwiftUI

@main
struct ListenMacApp: App {
  @NSApplicationDelegateAdaptor(ApplicationDelegate.self) private var appDelegate
  private let appController = ListenAppController.shared

  var body: some Scene {
    Window("Listen", id: "main") {
      ListenDesktopView(
        viewModel: appController.viewModel,
        loginItem: appController.loginItem
      )
        .frame(minWidth: 1120, minHeight: 720)
    }

    MenuBarExtra {
      MenuBarContent(
        viewModel: appController.viewModel,
        loginItem: appController.loginItem
      )
    } label: {
      MenuBarLabel(viewModel: appController.viewModel)
    }
    .menuBarExtraStyle(.menu)
  }
}

@MainActor
private final class ListenAppController {
  static let shared = ListenAppController()

  let viewModel = AppViewModel()
  let loginItem = LaunchAtLoginController()

  private init() {}
}

private final class ApplicationDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.regular)
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    false
  }
}

// MARK: - Menu bar

private struct MenuBarLabel: View {
  @ObservedObject var viewModel: AppViewModel

  var body: some View {
    Text(viewModel.isRecording ? "REC" : "L")
  }
}

private struct MenuBarContent: View {
  @ObservedObject var viewModel: AppViewModel
  @ObservedObject var loginItem: LaunchAtLoginController
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    Text(viewModel.isRecording ? "Listen is recording" : "Listen")
    Text(viewModel.statusMessage)
    Divider()
    Button(viewModel.isRecording ? "Stop Recording" : "Start Recording") {
      if viewModel.isRecording {
        viewModel.stopRecording()
      } else {
        viewModel.startRecording()
      }
    }
    Button("Open Listen Window") {
      openWindow(id: "main")
      NSApp.activate(ignoringOtherApps: true)
    }
    Button("Open Latest Transcript Note") {
      viewModel.openLatestTranscriptFile()
    }
    .disabled(viewModel.sessions.isEmpty)
    Button("Open Saved Sessions Folder") {
      viewModel.openSessionsDirectory()
    }
    Divider()
    Toggle("Launch at Login", isOn: Binding(
      get: { loginItem.isEnabled },
      set: { loginItem.setEnabled($0) }
    ))
    Divider()
    Button("Quit Listen") {
      NSApp.terminate(nil)
    }
    .keyboardShortcut("q")
  }
}

// MARK: - Launch at login

@MainActor
private final class LaunchAtLoginController: ObservableObject {
  @Published var isEnabled = false
  @Published var errorMessage: String?

  init() {
    refresh()
  }

  func setEnabled(_ enabled: Bool) {
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
      refresh()
    } catch {
      refresh()
      errorMessage = "Launch at login needs the app installed in Applications and approved by macOS."
      isEnabled = false
    }
  }

  func refresh() {
    errorMessage = nil

    switch SMAppService.mainApp.status {
    case .enabled:
      isEnabled = true
    case .requiresApproval:
      isEnabled = false
      errorMessage = "Approve Listen in System Settings > General > Login Items to finish enabling launch at login."
    case .notFound, .notRegistered:
      isEnabled = false
    @unknown default:
      isEnabled = false
    }
  }
}

// MARK: - Main window

private struct ListenDesktopView: View {
  @ObservedObject var viewModel: AppViewModel
  @ObservedObject var loginItem: LaunchAtLoginController

  var body: some View {
    NavigationSplitView {
      ListenSidebar(
        viewModel: viewModel,
        loginItem: loginItem
      )
        .navigationSplitViewColumnWidth(min: 290, ideal: 330, max: 360)
    } detail: {
      ListenDetailPane(viewModel: viewModel)
    }
    .background(ListenTheme.windowBackground)
  }
}

private struct ListenSidebar: View {
  @ObservedObject var viewModel: AppViewModel
  @ObservedObject var loginItem: LaunchAtLoginController

  var body: some View {
    ZStack {
      ListenTheme.sidebarBackground
        .ignoresSafeArea()

      VStack(alignment: .leading, spacing: 18) {
        HeaderCard(
          viewModel: viewModel,
          loginItem: loginItem
        )

        VStack(alignment: .leading, spacing: 10) {
          Text("Recent Sessions")
            .font(.title3.weight(.semibold))
            .foregroundStyle(ListenTheme.primaryText)

          Text("Pick one to see the full transcript on the right.")
            .font(.caption)
            .foregroundStyle(ListenTheme.secondaryText)

          if viewModel.sessions.isEmpty {
            EmptyStateCard()
          } else {
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(viewModel.sessions.prefix(20)) { summary in
                  SessionSummaryRow(
                    summary: summary,
                    isSelected: summary.id == viewModel.selectedSession?.id
                  )
                  .onTapGesture {
                    viewModel.loadSession(summary)
                  }
                }
              }
              .padding(.vertical, 2)
            }
          }
        }

        Spacer(minLength: 0)
      }
      .padding(22)
    }
  }
}

private struct ListenDetailPane: View {
  @ObservedObject var viewModel: AppViewModel
  @State private var transcriptSearch = ""

  var body: some View {
    ZStack {
      ListenTheme.detailBackground
        .ignoresSafeArea()

      if viewModel.isRecording {
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            LiveSessionCard(viewModel: viewModel)
            LiveTranscriptPane(segments: viewModel.liveSegments)
          }
          .padding(28)
        }
      } else if let session = viewModel.selectedSession {
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            SessionHeroCard(viewModel: viewModel, session: session)
            TranscriptPane(session: session, searchQuery: $transcriptSearch)
          }
          .padding(28)
        }
      } else {
        VStack(alignment: .leading, spacing: 12) {
          Text("No session selected")
            .font(.system(size: 34, weight: .bold, design: .serif))
            .foregroundStyle(ListenTheme.primaryText)
          Text("Record something new or pick a session from the left to make the transcript appear here.")
            .font(.title3)
            .foregroundStyle(ListenTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(28)
      }
    }
  }
}

private struct LiveSessionCard: View {
  @ObservedObject var viewModel: AppViewModel

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 8) {
          Text("Live Session")
            .font(.system(size: 38, weight: .bold, design: .serif))
            .foregroundStyle(ListenTheme.primaryText)
          Text("Transcript appears as you speak, every 30 seconds.")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(ListenTheme.secondaryText)
        }

        Spacer()

        if let startedAt = viewModel.recordingStartedAt {
          TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .trailing, spacing: 4) {
              Text("Elapsed")
                .font(.caption)
                .foregroundStyle(ListenTheme.secondaryText)
              Text(formatDuration(from: startedAt, to: context.date))
                .font(.title3.weight(.semibold))
                .foregroundStyle(ListenTheme.recording)
            }
          }
        }
      }

      HStack(spacing: 10) {
        StatPill(label: "Status", value: viewModel.statusMessage)
        StatPill(label: "Mac audio", value: viewModel.systemAudioStatusLabel)
        StatPill(label: "Segments", value: "\(viewModel.liveSegments.count)")
      }

      Button("Stop Recording") {
        viewModel.stopRecording()
      }
      .buttonStyle(.borderedProminent)
      .tint(ListenTheme.recording)
      .controlSize(.large)
      .font(.headline)
    }
    .padding(24)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ListenTheme.cardBackground)
    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    .shadow(color: .black.opacity(0.06), radius: 20, y: 8)
  }
}

private struct LiveTranscriptPane: View {
  let segments: [TranscriptSegment]

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      VStack(alignment: .leading, spacing: 6) {
        Text("Live Transcript")
          .font(.system(size: 30, weight: .bold, design: .serif))
          .foregroundStyle(ListenTheme.primaryText)
        Text("New lines appear every 30 seconds as audio is transcribed.")
          .font(.subheadline)
          .foregroundStyle(ListenTheme.secondaryText)
      }

      if segments.isEmpty {
        HStack(spacing: 10) {
          ProgressView()
            .controlSize(.small)
          Text("Waiting for the first 30 seconds of audio…")
            .foregroundStyle(ListenTheme.secondaryText)
        }
        .padding(.top, 4)
      } else {
        LazyVStack(alignment: .leading, spacing: 12) {
          ForEach(segments) { segment in
            TranscriptSegmentCard(segment: segment, searchQuery: "")
          }
        }
      }
    }
    .padding(24)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ListenTheme.cardBackground)
    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    .shadow(color: .black.opacity(0.05), radius: 18, y: 8)
  }
}

// MARK: - Sidebar cards

private struct HeaderCard: View {
  @ObservedObject var viewModel: AppViewModel
  @ObservedObject var loginItem: LaunchAtLoginController

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 8) {
          Text("Listen")
            .font(.system(size: 34, weight: .bold, design: .serif))
            .foregroundStyle(ListenTheme.primaryText)
          Text("Capture your microphone and Mac audio, then keep the result as a readable note.")
            .font(.subheadline)
            .foregroundStyle(ListenTheme.secondaryText)
        }

        Spacer()

        StatusBadge(isRecording: viewModel.isRecording)
      }

      Group {
        if viewModel.isRecording {
          Button("Stop Recording") {
            viewModel.stopRecording()
          }
        } else {
          Button("Record New Session") {
            viewModel.startRecording()
          }
        }
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .font(.headline)
      .tint(viewModel.isRecording ? ListenTheme.recording : ListenTheme.primaryAction)

      Button("Open Saved Sessions") {
        viewModel.openSessionsDirectory()
      }
      .buttonStyle(.bordered)

      HStack(spacing: 10) {
        StatPill(label: "Status", value: viewModel.statusMessage)
        StatPill(label: "Mac audio", value: viewModel.systemAudioStatusLabel)
        StatPill(label: "Model", value: viewModel.currentModelLabel)
      }

      if let startedAt = viewModel.recordingStartedAt {
        TimelineView(.periodic(from: .now, by: 1)) { context in
          StatPill(label: "Elapsed", value: formatDuration(from: startedAt, to: context.date))
        }
      }

      LaunchAtLoginToggle(loginItem: loginItem)
      .toggleStyle(.switch)

      if let error = loginItem.errorMessage ?? viewModel.lastError {
        Text(error)
          .font(.caption)
          .foregroundStyle(ListenTheme.warning)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(22)
    .background(ListenTheme.cardBackground)
    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    .shadow(color: .black.opacity(0.06), radius: 20, y: 8)
  }
}

private struct LaunchAtLoginToggle: View {
  @ObservedObject var loginItem: LaunchAtLoginController

  var body: some View {
    Toggle(isOn: Binding(
      get: { loginItem.isEnabled },
      set: { loginItem.setEnabled($0) }
    )) {
      Text("Launch at login")
        .font(.subheadline.weight(.medium))
        .foregroundStyle(ListenTheme.primaryText)
    }
  }
}

private struct EmptyStateCard: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Nothing recorded yet")
        .font(.headline)
        .foregroundStyle(ListenTheme.primaryText)
      Text("Use the big Record button above or the LISTEN control in the top menu bar.")
        .font(.caption)
        .foregroundStyle(ListenTheme.secondaryText)
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ListenTheme.cardBackground)
    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    .shadow(color: .black.opacity(0.05), radius: 12, y: 4)
  }
}

private struct SessionSummaryRow: View {
  let summary: StoredSessionSummary
  let isSelected: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(summary.startedAt.formatted(date: .abbreviated, time: .shortened))
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(ListenTheme.primaryText)
        Spacer()
        if let endedAt = summary.endedAt {
          Text(formatDuration(from: summary.startedAt, to: endedAt))
            .font(.caption.monospacedDigit())
            .foregroundStyle(ListenTheme.secondaryText)
        }
      }

      Text(summary.transcriptPreview.isEmpty ? "No transcript saved yet." : summary.transcriptPreview)
        .font(.caption)
        .foregroundStyle(ListenTheme.secondaryText)
        .lineLimit(3)

      if !summary.qualityFlags.isEmpty {
        Text(summary.qualityFlags.map(qualityFlagLabel).joined(separator: ", "))
          .font(.caption2.weight(.medium))
          .padding(.horizontal, 8)
          .padding(.vertical, 4)
          .background(ListenTheme.warning.opacity(0.14))
          .clipShape(Capsule())
          .foregroundStyle(ListenTheme.warning)
      }
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .fill(isSelected ? ListenTheme.selectedCard : ListenTheme.cardBackground)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .stroke(isSelected ? ListenTheme.selectedOutline : .clear, lineWidth: 2)
    )
    .shadow(color: .black.opacity(isSelected ? 0.08 : 0.04), radius: 14, y: 6)
    .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
  }
}

// MARK: - Detail pane cards

private struct SessionHeroCard: View {
  @ObservedObject var viewModel: AppViewModel
  let session: ListenSession

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 8) {
          Text(sessionTitle(session))
            .font(.system(size: 38, weight: .bold, design: .serif))
            .foregroundStyle(ListenTheme.primaryText)
          Text("Transcript note ready")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(ListenTheme.secondaryText)
          if session.qualityFlags?.contains(.partialCapture) == true {
            Text("This session may be missing some Mac audio.")
              .font(.caption.weight(.medium))
              .foregroundStyle(ListenTheme.warning)
          }
        }

        Spacer()

        VStack(alignment: .trailing, spacing: 4) {
          Text("Duration")
            .font(.caption)
            .foregroundStyle(ListenTheme.secondaryText)
          Text(formatDuration(for: session))
            .font(.title3.weight(.semibold))
            .foregroundStyle(ListenTheme.primaryText)
        }
      }

      HStack(spacing: 10) {
        StatPill(label: "Sources", value: sourceSummary(for: session))
        StatPill(label: "Segments", value: "\(session.segments.count)")
        if let transcriptionRun = session.transcriptionRun {
          StatPill(label: "Transcribed", value: formatMilliseconds(transcriptionRun.totalWallTimeMs))
        }
      }

      HStack(spacing: 10) {
        Button("Open Transcript Note") {
          viewModel.openSelectedTranscriptFile()
        }
        .buttonStyle(.borderedProminent)
        .tint(ListenTheme.primaryAction)

        Button("Copy Transcript") {
          copyToPasteboard(session.exports.md ?? session.exports.txt ?? flattenTranscript(session.segments))
        }
        .buttonStyle(.bordered)

        Button("Show Session Files") {
          viewModel.revealSelectedSessionDirectory()
        }
        .buttonStyle(.bordered)
      }
    }
    .padding(24)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ListenTheme.cardBackground)
    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    .shadow(color: .black.opacity(0.06), radius: 20, y: 8)
  }
}

private struct TranscriptPane: View {
  let session: ListenSession
  @Binding var searchQuery: String

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 6) {
          Text("Transcript")
            .font(.system(size: 30, weight: .bold, design: .serif))
            .foregroundStyle(ListenTheme.primaryText)
          Text("Search it, copy it, or open the Markdown note from the session header.")
            .font(.subheadline)
            .foregroundStyle(ListenTheme.secondaryText)
        }

        Spacer()

        TextField("Search transcript", text: $searchQuery)
          .textFieldStyle(.roundedBorder)
          .frame(width: 240)
      }

      if filteredSegments.isEmpty {
        Text(searchQuery.isEmpty ? "No transcript content is available yet." : "No transcript lines match that search.")
          .foregroundStyle(ListenTheme.secondaryText)
      } else {
        LazyVStack(alignment: .leading, spacing: 12) {
          ForEach(filteredSegments) { segment in
            TranscriptSegmentCard(segment: segment, searchQuery: searchQuery)
          }
        }
      }
    }
    .padding(24)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(ListenTheme.cardBackground)
    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
    .shadow(color: .black.opacity(0.05), radius: 18, y: 8)
  }

  private var filteredSegments: [TranscriptSegment] {
    guard !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      return session.segments
    }

    let query = searchQuery.lowercased()
    return session.segments.filter { segment in
      segment.text.lowercased().contains(query)
    }
  }
}

private struct TranscriptSegmentCard: View {
  let segment: TranscriptSegment
  let searchQuery: String

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text(segment.source == .mic ? "Mic" : "System")
          .font(.caption.weight(.semibold))
          .padding(.horizontal, 10)
          .padding(.vertical, 5)
          .background(sourceColor.opacity(0.12))
          .clipShape(Capsule())
          .foregroundStyle(sourceColor)

        Text(formatTimestamp(segment.startMs, separator: "."))
          .font(.caption.monospacedDigit())
          .foregroundStyle(ListenTheme.secondaryText)

        Spacer()

        if let confidence = segment.confidence {
          Text("\(Int(confidence * 100))%")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(ListenTheme.secondaryText)
        }
      }

      Text(segment.text)
        .font(.body)
        .foregroundStyle(ListenTheme.primaryText)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(16)
    .background(ListenTheme.segmentBackground)
    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .stroke(searchMatches ? sourceColor.opacity(0.45) : .clear, lineWidth: 2)
    )
  }

  private var sourceColor: Color {
    segment.source == .mic ? ListenTheme.primaryAction : ListenTheme.systemAudio
  }

  private var searchMatches: Bool {
    guard !searchQuery.isEmpty else { return false }
    return segment.text.localizedCaseInsensitiveContains(searchQuery)
  }
}

// MARK: - Shared components

private struct StatusBadge: View {
  let isRecording: Bool

  var body: some View {
    HStack(spacing: 6) {
      Circle()
        .fill(isRecording ? ListenTheme.recording : ListenTheme.ready)
        .frame(width: 8, height: 8)
      Text(isRecording ? "REC" : "Ready")
        .font(.caption.weight(.semibold))
        .foregroundStyle(ListenTheme.primaryText)
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 6)
    .background(Color.white)
    .clipShape(Capsule())
  }
}

private struct StatPill: View {
  let label: String
  let value: String

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label.uppercased())
        .font(.caption2.weight(.semibold))
        .foregroundStyle(ListenTheme.secondaryText)
      Text(value)
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(ListenTheme.primaryText)
        .lineLimit(1)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(Color.white)
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
  }
}

// MARK: - Theme

private enum ListenTheme {
  static let ready = Color(red: 0.24, green: 0.71, blue: 0.47)
  static let recording = Color(red: 0.89, green: 0.29, blue: 0.25)
  static let primaryAction = Color(red: 0.09, green: 0.58, blue: 0.67)
  static let systemAudio = Color(red: 0.84, green: 0.63, blue: 0.24)
  static let warning = Color(red: 0.78, green: 0.46, blue: 0.11)
  static let primaryText = Color(red: 0.12, green: 0.16, blue: 0.18)
  static let secondaryText = Color(red: 0.39, green: 0.44, blue: 0.47)
  static let windowBackground = Color(red: 0.95, green: 0.94, blue: 0.91)
  static let sidebarBackground = LinearGradient(
    colors: [
      Color(red: 0.93, green: 0.95, blue: 0.94),
      Color(red: 0.91, green: 0.94, blue: 0.92)
    ],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
  )
  static let detailBackground = LinearGradient(
    colors: [
      Color(red: 0.97, green: 0.96, blue: 0.94),
      Color(red: 0.95, green: 0.94, blue: 0.92)
    ],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
  )
  static let cardBackground = Color.white.opacity(0.92)
  static let selectedCard = Color(red: 0.88, green: 0.95, blue: 0.97)
  static let selectedOutline = Color(red: 0.14, green: 0.60, blue: 0.69)
  static let segmentBackground = Color(red: 0.98, green: 0.98, blue: 0.97)
}

// MARK: - Helpers

private func copyToPasteboard(_ text: String) {
  let pasteboard = NSPasteboard.general
  pasteboard.clearContents()
  pasteboard.setString(text, forType: .string)
}

private func sessionTitle(_ session: ListenSession) -> String {
  "Session \(session.startedAt.formatted(date: .abbreviated, time: .shortened))"
}

private func qualityFlagLabel(_ flag: QualityFlag) -> String {
  switch flag {
  case .empty:
    return "empty"
  case .noisy:
    return "noisy"
  case .interrupted:
    return "interrupted"
  case .lowConfidence:
    return "low confidence"
  case .partialCapture:
    return "partial capture"
  }
}

private func formatDuration(from start: Date, to end: Date) -> String {
  let interval = max(0, Int(end.timeIntervalSince(start)))
  let hours = interval / 3_600
  let minutes = (interval % 3_600) / 60
  let seconds = interval % 60

  if hours > 0 {
    return String(format: "%02d:%02d:%02d", hours, minutes, seconds)
  }

  return String(format: "%02d:%02d", minutes, seconds)
}

private func formatDuration(for session: ListenSession) -> String {
  guard let endedAt = session.endedAt else {
    return "In progress"
  }
  return formatDuration(from: session.startedAt, to: endedAt)
}

private func sourceSummary(for session: ListenSession) -> String {
  let labels = session.sources.map { $0.id == .mic ? "Mic" : "System" }
  return labels.isEmpty ? "None" : labels.joined(separator: " + ")
}

private func formatMilliseconds(_ value: Int) -> String {
  if value >= 1_000 {
    return String(format: "%.2fs", Double(value) / 1_000.0)
  }
  return "\(value) ms"
}
