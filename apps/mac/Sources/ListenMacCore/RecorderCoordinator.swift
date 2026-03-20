import AVFoundation
import Foundation

public struct PreparedSourceTrack: Sendable {
  public var track: SourceTrack
  public var normalizedURL: URL
  public var captureDiagnostics: CaptureArtifact.Diagnostics?
}

public struct CompletedRecording: Sendable {
  public var sessionID: String
  public var startedAt: Date
  public var endedAt: Date
  public var preparedTracks: [PreparedSourceTrack]
  public var finalMicChunkNormalizedURL: URL?
  public var finalMicChunkOffsetMs: Int
  public var warnings: [String]
}

public final class RecorderCoordinator: @unchecked Sendable {
  private let microphoneRecorder: MicrophoneRecorder
  private let systemRecorder: SystemAudioRecorder
  private let normalizer: AudioNormalizer
  private let sessionStore: SessionStore

  private var activeSessionID: String?
  private var startedAt: Date?
  public private(set) var lastStartWarning: String?
  public var onRecordingError: (@Sendable (String) -> Void)?
  public var onSystemAudioStatusChange: (@Sendable (SystemAudioCaptureStatus) -> Void)? {
    didSet {
      systemRecorder.onStatusChange = onSystemAudioStatusChange
    }
  }

  public init(
    microphoneRecorder: MicrophoneRecorder = .init(),
    systemRecorder: SystemAudioRecorder = .init(),
    normalizer: AudioNormalizer = .init(),
    sessionStore: SessionStore
  ) {
    self.microphoneRecorder = microphoneRecorder
    self.systemRecorder = systemRecorder
    self.normalizer = normalizer
    self.sessionStore = sessionStore
  }

  public func startRecording() throws {
    guard activeSessionID == nil else { return }
    lastStartWarning = nil

    microphoneRecorder.onError = { [weak self] message in
      self?.onRecordingError?(message)
    }
    systemRecorder.onError = { [weak self] message in
      self?.onRecordingError?(message)
    }
    systemRecorder.onStatusChange = onSystemAudioStatusChange

    let startedAt = Date()
    let sessionID = Self.makeSessionID(for: startedAt)
    let sessionDirectory = sessionStore.sessionDirectory(id: sessionID)
    try FileManager.default.createDirectory(at: sessionDirectory, withIntermediateDirectories: true)

    let micRawURL = sessionDirectory.appendingPathComponent("mic.wav")
    try microphoneRecorder.start(outputURL: micRawURL)

    if systemRecorder.isAvailable {
      let systemRawURL = sessionDirectory.appendingPathComponent("system.wav")
      do {
        try systemRecorder.start(outputURL: systemRawURL)
      } catch {
        lastStartWarning = "System audio unavailable for this session: \(error.localizedDescription)"
      }
    }

    activeSessionID = sessionID
    self.startedAt = startedAt
  }

  public func rotateMicChunk() throws -> RotatedChunk? {
    guard activeSessionID != nil else { return nil }
    return try microphoneRecorder.rotateChunk()
  }

  public func stopRecording() async throws -> CompletedRecording {
    guard let sessionID = activeSessionID, let startedAt else {
      throw RecorderCoordinatorError.noActiveSession
    }

    defer {
      activeSessionID = nil
      self.startedAt = nil
      self.lastStartWarning = nil
      microphoneRecorder.onError = nil
      systemRecorder.onError = nil
    }

    let endedAt = Date()
    let sessionDirectory = sessionStore.sessionDirectory(id: sessionID)
    var preparedTracks: [PreparedSourceTrack] = []
    var errors: [String] = []

    let finalMicChunkOffsetMs = microphoneRecorder.finalChunkOffsetMs

    // Stop mic — concatenates all chunks into mic.wav (keeps chunk files for tail normalization)
    do {
      if let artifact = try await microphoneRecorder.stop() {
        let normalizedURL = sessionDirectory.appendingPathComponent("mic-16k.wav")
        try normalizer.normalizeToMono16k(inputURL: artifact.rawURL, outputURL: normalizedURL)
        preparedTracks.append(PreparedSourceTrack(
          track: SourceTrack(
            id: .mic,
            rawPath: artifact.rawURL.path,
            asrInputPath: normalizedURL.path,
            sampleRateHz: 16_000,
            channels: 1,
            offsetMs: 0
          ),
          normalizedURL: normalizedURL,
          captureDiagnostics: artifact.diagnostics
        ))
      }
    } catch {
      errors.append("microphone: \(error.localizedDescription)")
    }

    // Normalize the final mic chunk separately so the view model can transcribe just that piece.
    // This must happen after stop() (which finalizes the file) but before cleanupChunkFiles().
    var finalChunkNormalized: URL?
    let lastChunkURL = microphoneRecorder.completedChunkURLs.last
    if let lastChunkURL, FileManager.default.fileExists(atPath: lastChunkURL.path) {
      let normURL = sessionDirectory.appendingPathComponent("mic-tail-16k.wav")
      do {
        try normalizer.normalizeToMono16k(inputURL: lastChunkURL, outputURL: normURL)
        finalChunkNormalized = normURL
      } catch {
        // Non-fatal: view model can still use accumulated live segments
      }
    }

    microphoneRecorder.cleanupChunkFiles()

    // Stop system audio
    do {
      if let artifact = try await systemRecorder.stop() {
        let normalizedURL = sessionDirectory.appendingPathComponent("system-16k.wav")
        try normalizer.normalizeToMono16k(inputURL: artifact.rawURL, outputURL: normalizedURL)
        if let diagnostics = artifact.diagnostics, !diagnostics.hadAudibleSignal {
          errors.append("system audio: audio was routed, but no audible Mac playback was detected in this recording.")
        }
        preparedTracks.append(PreparedSourceTrack(
          track: SourceTrack(
            id: .system,
            rawPath: artifact.rawURL.path,
            asrInputPath: normalizedURL.path,
            sampleRateHz: 16_000,
            channels: 1,
            offsetMs: 0
          ),
          normalizedURL: normalizedURL,
          captureDiagnostics: artifact.diagnostics
        ))
      }
    } catch {
      errors.append("system audio: \(error.localizedDescription)")
    }

    if systemRecorder.isAvailable && !preparedTracks.contains(where: { $0.track.id == .system }) {
      errors.append("system audio: no Mac playback was captured for this session.")
    }

    if !errors.isEmpty && preparedTracks.isEmpty {
      throw RecorderCoordinatorError.captureFailed(errors.joined(separator: "\n"))
    }

    return CompletedRecording(
      sessionID: sessionID,
      startedAt: startedAt,
      endedAt: endedAt,
      preparedTracks: preparedTracks,
      finalMicChunkNormalizedURL: finalChunkNormalized,
      finalMicChunkOffsetMs: finalMicChunkOffsetMs,
      warnings: errors
    )
  }

  private static func makeSessionID(for date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .current
    let shortID = UUID().uuidString.prefix(8).lowercased()
    return "listen-\(formatter.string(from: date))-\(shortID)"
  }
}

public enum RecorderCoordinatorError: Error {
  case noActiveSession
  case captureFailed(String)
}
