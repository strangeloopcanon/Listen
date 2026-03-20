import Foundation

public protocol TranscriptionService: Sendable {
  func transcribe(audioURL: URL, source: SourceKind, modelURL: URL) async throws -> TranscriptionOutput
}

public struct TranscriptionOutput: Sendable {
  public var segments: [TranscriptSegment]
  public var sourceRun: TranscriptionSourceRun

  public init(segments: [TranscriptSegment], sourceRun: TranscriptionSourceRun) {
    self.segments = segments
    self.sourceRun = sourceRun
  }
}

public final class WhisperCLITranscriptionService: TranscriptionService, @unchecked Sendable {
  public init() {}

  public func transcribe(audioURL: URL, source: SourceKind, modelURL: URL) async throws -> TranscriptionOutput {
    guard let cliURL = ListenConfiguration.asrCLIURL else {
      throw TranscriptionServiceError.missingCLI("Set LISTEN_ASR_CLI or build the native CLI into build/native/asr/listen-asr-cli.")
    }

    let process = Process()
    process.executableURL = cliURL
    process.arguments = [
      "transcribe",
      "--model", modelURL.path,
      "--audio", audioURL.path,
      "--source", source.rawValue,
      "--language", "en",
      "--threads", String(ListenConfiguration.recommendedThreadCount),
      "--chunk-ms", String(ListenConfiguration.transcriptionChunkMs),
      "--overlap-ms", String(ListenConfiguration.transcriptionOverlapMs)
    ]

    let stdout = Pipe()
    let stderr = Pipe()
    process.standardOutput = stdout
    process.standardError = stderr
    try process.run()
    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
      let data = stderr.fileHandleForReading.readDataToEndOfFile()
      let message = String(data: data, encoding: .utf8) ?? "Unknown transcription failure."
      throw TranscriptionServiceError.failed(message)
    }

    let data = stdout.fileHandleForReading.readDataToEndOfFile()
    let payload = try JSONDecoder().decode(ASRResponse.self, from: data)
    let segments = payload.segments.map { segment in
      TranscriptSegment(
        source: segment.source,
        startMs: segment.startMs,
        endMs: segment.endMs,
        text: segment.text,
        confidence: segment.confidence
      )
    }

    return TranscriptionOutput(
      segments: segments,
      sourceRun: TranscriptionSourceRun(
        source: source,
        audioDurationMs: payload.audioDurationMs,
        wallTimeMs: payload.wallTimeMs,
        peakRssBytes: payload.peakRssBytes,
        segmentCount: payload.segmentCount
      )
    )
  }
}

private struct ASRResponse: Decodable {
  struct Segment: Decodable {
    var source: SourceKind
    var startMs: Int
    var endMs: Int
    var text: String
    var confidence: Double?
  }

  var audioDurationMs: Int
  var wallTimeMs: Int
  var peakRssBytes: UInt64?
  var segmentCount: Int
  var segments: [Segment]
}

public enum TranscriptionServiceError: Error {
  case missingCLI(String)
  case failed(String)
}
