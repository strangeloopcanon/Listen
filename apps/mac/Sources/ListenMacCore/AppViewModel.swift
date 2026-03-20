import AVFoundation
import Foundation
import SwiftUI

@MainActor
public final class AppViewModel: ObservableObject {
  @Published public private(set) var isRecording = false
  @Published public private(set) var recordingStartedAt: Date?
  @Published public private(set) var sessions: [StoredSessionSummary] = []
  @Published public var selectedSession: ListenSession?
  @Published public var statusMessage: String = "Ready"
  @Published public var lastError: String?
  @Published public private(set) var liveSegments: [TranscriptSegment] = []
  @Published public private(set) var systemAudioStatus = SystemAudioCaptureStatus(
    state: .unavailable,
    peakLevel: 0,
    hadFrames: false
  )

  private let sessionStore: SessionStore
  private let recorder: RecorderCoordinator
  private let transcriptionService: TranscriptionService
  private var liveTranscriptionTask: Task<Void, Never>?
  private var systemAudioWatchdogTask: Task<Void, Never>?

  public init(
    sessionStore: SessionStore = try! SessionStore(),
    transcriptionService: TranscriptionService = WhisperCLITranscriptionService()
  ) {
    self.sessionStore = sessionStore
    self.transcriptionService = transcriptionService
    self.recorder = RecorderCoordinator(sessionStore: sessionStore)
    loadSessions()
  }

  public func loadSessions() {
    do {
      sessions = try sessionStore.loadSessionSummaries()
      lastError = nil
      if selectedSession == nil, let first = sessions.first {
        selectedSession = try? sessionStore.loadSession(id: first.id)
      }
    } catch {
      lastError = "Failed to load sessions: \(error.localizedDescription)"
    }
  }

  public func startRecording() {
    guard !isRecording else { return }
    do {
      recorder.onRecordingError = { [weak self] message in
        Task { @MainActor [weak self] in
          self?.lastError = message
        }
      }
      recorder.onSystemAudioStatusChange = { [weak self] status in
        Task { @MainActor [weak self] in
          self?.handleSystemAudioStatusChange(status)
        }
      }

      try recorder.startRecording()
      isRecording = true
      recordingStartedAt = Date()
      liveSegments = []
      systemAudioWatchdogTask?.cancel()

      if let warning = recorder.lastStartWarning {
        systemAudioStatus = SystemAudioCaptureStatus(state: .unavailable, peakLevel: 0, hadFrames: false)
        statusMessage = activeRecordingStatusMessage()
        lastError = warning
      } else {
        systemAudioStatus = SystemAudioCaptureStatus(state: .checking, peakLevel: 0, hadFrames: false)
        statusMessage = activeRecordingStatusMessage()
        lastError = nil
        scheduleSystemAudioWatchdog()
      }

      startLiveTranscription()
    } catch {
      isRecording = false
      recordingStartedAt = nil
      statusMessage = "Failed"
      lastError = "Unable to start recording: \(error.localizedDescription)"
    }
  }

  public func stopRecording() {
    guard isRecording else { return }

    liveTranscriptionTask?.cancel()
    let pendingLiveTask = liveTranscriptionTask
    liveTranscriptionTask = nil
    systemAudioWatchdogTask?.cancel()
    systemAudioWatchdogTask = nil

    Task {
      do {
        if pendingLiveTask != nil {
          statusMessage = "Finishing live chunk…"
          await pendingLiveTask?.value
        }

        statusMessage = "Stopping…"
        let modelURL = ListenConfiguration.defaultModelURL

        let completed = try await Task.detached(priority: .userInitiated) { [recorder] in
          try await recorder.stopRecording()
        }.value

        var micSegments = liveSegments

        if micSegments.isEmpty && completed.finalMicChunkNormalizedURL == nil,
           let modelURL,
           let micTrack = completed.preparedTracks.first(where: { $0.track.id == .mic }) {
          // Short recording: no live loop ran and no separate tail chunk.
          // Transcribe the full mic track.
          statusMessage = "Transcribing microphone audio…"
          let transcriptionService = self.transcriptionService
          let normalizedURL = micTrack.normalizedURL

          let fullResult = try await Task.detached(priority: .userInitiated) {
            try await transcriptionService.transcribe(audioURL: normalizedURL, source: .mic, modelURL: modelURL)
          }.value
          micSegments = fullResult.segments
        } else if let modelURL, let tailURL = completed.finalMicChunkNormalizedURL {
          statusMessage = "Transcribing final audio…"
          let offsetMs = completed.finalMicChunkOffsetMs
          let transcriptionService = self.transcriptionService

          let tailResult = try await Task.detached(priority: .userInitiated) {
            try await transcriptionService.transcribe(audioURL: tailURL, source: .mic, modelURL: modelURL)
          }.value

          let adjusted = tailResult.segments.map { seg in
            TranscriptSegment(
              source: seg.source,
              startMs: seg.startMs + offsetMs,
              endMs: seg.endMs + offsetMs,
              speaker: seg.speaker,
              text: seg.text,
              confidence: seg.confidence
            )
          }
          micSegments.append(contentsOf: adjusted)
        }

        // Transcribe system audio (batch — the full file)
        var systemSegments: [TranscriptSegment] = []
        if let modelURL,
           let systemTrack = completed.preparedTracks.first(where: { $0.track.id == .system }),
           systemTrack.captureDiagnostics?.hadAudibleSignal != false {
          statusMessage = "Transcribing system audio…"
          let transcriptionService = self.transcriptionService
          let normalizedURL = systemTrack.normalizedURL

          let systemResult = try await Task.detached(priority: .userInitiated) {
            try await transcriptionService.transcribe(audioURL: normalizedURL, source: .system, modelURL: modelURL)
          }.value
          systemSegments = systemResult.segments
        }

        // Build the final session
        let allSegments = mergedSegments(micSegments + systemSegments)
        var session = ListenSession(
          id: completed.sessionID,
          startedAt: completed.startedAt,
          endedAt: completed.endedAt,
          device: SessionDevice(
            platform: "mac",
            model: Host.current().localizedName,
            appVersion: ListenConfiguration.appVersion
          ),
          sources: completed.preparedTracks.map(\.track),
          segments: allSegments
        )
        session.qualityFlags = deriveQualityFlags(
          from: allSegments,
          sources: session.sources,
          platform: session.device.platform,
          warnings: completed.warnings
        )
        session.exports = buildExports(for: session)

        // Collect transcription run metadata
        var sourceRuns: [TranscriptionSourceRun] = []
        if let micTrack = completed.preparedTracks.first(where: { $0.track.id == .mic }) {
          sourceRuns.append(TranscriptionSourceRun(
            source: .mic,
            audioDurationMs: audioDurationMs(url: micTrack.normalizedURL),
            wallTimeMs: 0,
            peakRssBytes: nil,
            segmentCount: micSegments.count
          ))
        }
        if !systemSegments.isEmpty,
           let systemTrack = completed.preparedTracks.first(where: { $0.track.id == .system }) {
          sourceRuns.append(TranscriptionSourceRun(
            source: .system,
            audioDurationMs: audioDurationMs(url: systemTrack.normalizedURL),
            wallTimeMs: 0,
            peakRssBytes: nil,
            segmentCount: systemSegments.count
          ))
        }
        if !sourceRuns.isEmpty, let modelURL {
          session.transcriptionRun = TranscriptionRun(
            modelName: modelURL.lastPathComponent,
            chunkMs: ListenConfiguration.transcriptionChunkMs,
            overlapMs: ListenConfiguration.transcriptionOverlapMs,
            sourceRuns: sourceRuns.sorted { $0.source.rawValue < $1.source.rawValue },
            totalWallTimeMs: 0
          )
        }

        let sessionStore = self.sessionStore
        try await Task.detached(priority: .userInitiated) {
          try sessionStore.save(session: session)
        }.value

        selectedSession = session
        loadSessions()
        liveSegments = []
        statusMessage = "Session saved"
        var warnings = completed.warnings
        if modelURL == nil {
          warnings.append("No local model file was found in the app bundle or repo checkout.")
        }
        lastError = warnings.isEmpty ? nil : warnings.joined(separator: "\n")
        isRecording = false
        recordingStartedAt = nil
        systemAudioStatus = SystemAudioCaptureStatus(state: .unavailable, peakLevel: 0, hadFrames: false)
      } catch {
        lastError = "Stop/transcribe failed: \(error.localizedDescription)"
        statusMessage = "Failed"
        liveSegments = []
        isRecording = false
        recordingStartedAt = nil
        systemAudioStatus = SystemAudioCaptureStatus(state: .unavailable, peakLevel: 0, hadFrames: false)
      }
    }
  }

  // MARK: - Live transcription

  private func startLiveTranscription() {
    guard ListenConfiguration.defaultModelURL != nil else { return }

    liveTranscriptionTask = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(30))
        guard !Task.isCancelled else { break }
        guard let self else { break }

        do {
          guard let segments = try await self.transcribeNextChunk() else { continue }
          self.liveSegments.append(contentsOf: segments)
          guard !Task.isCancelled else { break }
          self.statusMessage = self.activeRecordingStatusMessage()
        } catch {
          guard !Task.isCancelled else { break }
          self.lastError = "Live transcription chunk failed: \(error.localizedDescription)"
        }
      }
    }
  }

  private func transcribeNextChunk() async throws -> [TranscriptSegment]? {
    guard let modelURL = ListenConfiguration.defaultModelURL else { return nil }

    guard let chunk = try recorder.rotateMicChunk() else { return nil }

    let workingURL = chunk.url.deletingLastPathComponent()
      .appendingPathComponent("chunk-work-\(chunk.offsetMs).wav")
    let normalizedURL = chunk.url.deletingLastPathComponent()
      .appendingPathComponent("chunk-norm-\(chunk.offsetMs).wav")
    let transcriptionService = self.transcriptionService
    let offsetMs = chunk.offsetMs

    try? FileManager.default.removeItem(at: workingURL)
    try FileManager.default.copyItem(at: chunk.url, to: workingURL)

    statusMessage = "Transcribing chunk…"

    defer {
      try? FileManager.default.removeItem(at: workingURL)
      try? FileManager.default.removeItem(at: normalizedURL)
    }

    return try await Task.detached(priority: .userInitiated) {
      let normalizer = AudioNormalizer()
      try normalizer.normalizeToMono16k(inputURL: workingURL, outputURL: normalizedURL)
      let result = try await transcriptionService.transcribe(
        audioURL: normalizedURL,
        source: .mic,
        modelURL: modelURL
      )

      return result.segments.map { seg in
        TranscriptSegment(
          source: seg.source,
          startMs: seg.startMs + offsetMs,
          endMs: seg.endMs + offsetMs,
          speaker: seg.speaker,
          text: seg.text,
          confidence: seg.confidence
        )
      }
    }.value
  }

  private func activeRecordingStatusMessage() -> String {
    if recorder.lastStartWarning != nil {
      return "Recording microphone only…"
    }

    switch systemAudioStatus.state {
    case .unavailable:
      return "Recording microphone only…"
    case .checking:
      return "Recording microphone. Checking Mac audio…"
    case .active:
      return "Recording microphone and Mac audio…"
    case .silent:
      return "Recording microphone. No Mac audio detected yet."
    }
  }

  // MARK: - Session browsing

  public func loadSession(_ summary: StoredSessionSummary) {
    do {
      selectedSession = try sessionStore.loadSession(id: summary.id)
      lastError = nil
    } catch {
      lastError = "Failed to open session: \(error.localizedDescription)"
    }
  }

  public var currentModelLabel: String {
    ListenConfiguration.defaultModelURL?.lastPathComponent ?? "No local model configured"
  }

  public var systemAudioStatusLabel: String {
    switch systemAudioStatus.state {
    case .unavailable:
      return "Unavailable"
    case .checking:
      return "Checking"
    case .active:
      return "Hearing audio"
    case .silent:
      return "No signal"
    }
  }

  public func openSessionsDirectory() {
    open(ListenConfiguration.applicationSupportDirectory.appendingPathComponent("sessions", isDirectory: true))
  }

  public func revealSelectedSessionDirectory() {
    guard let selectedSession else {
      lastError = "No session is selected."
      return
    }
    reveal(sessionStore.sessionDirectory(id: selectedSession.id))
  }

  public func openSelectedTranscriptFile() {
    guard let selectedSession else {
      lastError = "No session is selected."
      return
    }
    open(sessionStore.preferredTranscriptMarkdownURL(for: selectedSession))
  }

  public func openLatestTranscriptFile() {
    guard let latest = sessions.first else {
      lastError = "There are no saved sessions yet."
      return
    }

    do {
      let session = try sessionStore.loadSession(id: latest.id)
      selectedSession = session
      lastError = nil
      open(sessionStore.preferredTranscriptMarkdownURL(for: session))
    } catch {
      lastError = "Unable to open the latest transcript: \(error.localizedDescription)"
    }
  }

  public func openSelectedAudio(source: SourceKind) {
    guard
      let selectedSession,
      let track = selectedSession.sources.first(where: { $0.id == source })
    else {
      lastError = "No \(source.rawValue) track is available for the selected session."
      return
    }

    open(URL(fileURLWithPath: track.rawPath))
  }

  // MARK: - Private

  private func audioDurationMs(url: URL) -> Int {
    guard let file = try? AVAudioFile(forReading: url) else { return 0 }
    let sampleRate = file.processingFormat.sampleRate
    guard sampleRate > 0 else { return 0 }
    return Int(Double(file.length) / sampleRate * 1000)
  }

  private func handleSystemAudioStatusChange(_ status: SystemAudioCaptureStatus) {
    systemAudioStatus = status
    statusMessage = activeRecordingStatusMessage()
    if status.state == .active {
      systemAudioWatchdogTask?.cancel()
      if lastError?.contains("Mac audio") == true {
        lastError = nil
      }
    }
  }

  private func scheduleSystemAudioWatchdog() {
    systemAudioWatchdogTask = Task { [weak self] in
      try? await Task.sleep(for: .seconds(8))
      guard !Task.isCancelled else { return }
      await MainActor.run {
        guard let self, self.isRecording else { return }
        guard self.systemAudioStatus.state != .active else { return }
        self.systemAudioStatus = SystemAudioCaptureStatus(
          state: .silent,
          peakLevel: self.systemAudioStatus.peakLevel,
          hadFrames: self.systemAudioStatus.hadFrames
        )
        self.statusMessage = self.activeRecordingStatusMessage()
        self.lastError = "Listen has not detected any Mac audio yet. If you expect the other side of a meeting, make sure the call audio is actually playing through this Mac."
      }
    }
  }

  private func open(_ url: URL) {
    guard FileManager.default.fileExists(atPath: url.path) else {
      lastError = "Missing file: \(url.lastPathComponent)"
      return
    }

    do {
      try launchOpen(arguments: [url.path])
    } catch {
      lastError = "Unable to open \(url.lastPathComponent): \(error.localizedDescription)"
    }
  }

  private func reveal(_ url: URL) {
    guard FileManager.default.fileExists(atPath: url.path) else {
      lastError = "Missing item: \(url.lastPathComponent)"
      return
    }

    do {
      try launchOpen(arguments: ["-R", url.path])
    } catch {
      lastError = "Unable to reveal \(url.lastPathComponent): \(error.localizedDescription)"
    }
  }

  private func launchOpen(arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = arguments
    try process.run()
  }
}

public enum AppViewModelError: Error {
  case noCapturedAudio
}
