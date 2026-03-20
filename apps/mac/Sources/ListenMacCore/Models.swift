import Foundation

public enum SourceKind: String, Codable, CaseIterable, Sendable {
  case mic
  case system
}

public enum QualityFlag: String, Codable, Sendable, Hashable {
  case empty
  case noisy
  case interrupted = "interrupted"
  case lowConfidence = "low-confidence"
  case partialCapture = "partial-capture"
}

public struct SessionDevice: Codable, Sendable {
  public var platform: String
  public var model: String?
  public var appVersion: String

  public init(platform: String, model: String?, appVersion: String) {
    self.platform = platform
    self.model = model
    self.appVersion = appVersion
  }
}

public struct SourceTrack: Codable, Identifiable, Sendable {
  public var id: SourceKind
  public var rawPath: String
  public var asrInputPath: String
  public var sampleRateHz: Int
  public var channels: Int
  public var offsetMs: Int

  public init(
    id: SourceKind,
    rawPath: String,
    asrInputPath: String,
    sampleRateHz: Int,
    channels: Int,
    offsetMs: Int
  ) {
    self.id = id
    self.rawPath = rawPath
    self.asrInputPath = asrInputPath
    self.sampleRateHz = sampleRateHz
    self.channels = channels
    self.offsetMs = offsetMs
  }
}

public struct TranscriptSegment: Codable, Identifiable, Sendable {
  public var id: UUID = UUID()
  public var source: SourceKind
  public var startMs: Int
  public var endMs: Int
  public var speaker: String?
  public var text: String
  public var confidence: Double?

  enum CodingKeys: String, CodingKey {
    case source
    case startMs
    case endMs
    case speaker
    case text
    case confidence
  }

  public init(
    source: SourceKind,
    startMs: Int,
    endMs: Int,
    speaker: String? = nil,
    text: String,
    confidence: Double? = nil
  ) {
    self.source = source
    self.startMs = startMs
    self.endMs = endMs
    self.speaker = speaker
    self.text = text
    self.confidence = confidence
  }
}

public struct Takeaways: Codable, Sendable {
  public var title: String
  public var summary: String
  public var bullets: [String]
  public var actionItems: [String]
  public var decisions: [String]
  public var openQuestions: [String]
  public var tags: [String]
}

public struct SessionExports: Codable, Sendable {
  public var md: String?
  public var txt: String?
  public var json: String?
  public var srt: String?
  public var vtt: String?

  public init(md: String? = nil, txt: String? = nil, json: String? = nil, srt: String? = nil, vtt: String? = nil) {
    self.md = md
    self.txt = txt
    self.json = json
    self.srt = srt
    self.vtt = vtt
  }
}

public struct TranscriptionSourceRun: Codable, Sendable, Identifiable {
  public var id: SourceKind { source }
  public var source: SourceKind
  public var audioDurationMs: Int
  public var wallTimeMs: Int
  public var peakRssBytes: UInt64?
  public var segmentCount: Int

  public init(
    source: SourceKind,
    audioDurationMs: Int,
    wallTimeMs: Int,
    peakRssBytes: UInt64?,
    segmentCount: Int
  ) {
    self.source = source
    self.audioDurationMs = audioDurationMs
    self.wallTimeMs = wallTimeMs
    self.peakRssBytes = peakRssBytes
    self.segmentCount = segmentCount
  }
}

public struct TranscriptionRun: Codable, Sendable {
  public var modelName: String
  public var chunkMs: Int
  public var overlapMs: Int
  public var sourceRuns: [TranscriptionSourceRun]
  public var totalWallTimeMs: Int

  public init(
    modelName: String,
    chunkMs: Int,
    overlapMs: Int,
    sourceRuns: [TranscriptionSourceRun],
    totalWallTimeMs: Int
  ) {
    self.modelName = modelName
    self.chunkMs = chunkMs
    self.overlapMs = overlapMs
    self.sourceRuns = sourceRuns
    self.totalWallTimeMs = totalWallTimeMs
  }
}

public struct ListenSession: Codable, Identifiable, Sendable {
  public var id: String
  public var startedAt: Date
  public var endedAt: Date?
  public var device: SessionDevice
  public var sources: [SourceTrack]
  public var segments: [TranscriptSegment]
  public var exports: SessionExports
  public var transcriptionRun: TranscriptionRun?
  public var takeaways: Takeaways?
  public var qualityFlags: [QualityFlag]?

  public init(
    id: String = UUID().uuidString,
    startedAt: Date = Date(),
    endedAt: Date? = nil,
    device: SessionDevice,
    sources: [SourceTrack] = [],
    segments: [TranscriptSegment] = [],
    exports: SessionExports = .init(),
    transcriptionRun: TranscriptionRun? = nil,
    takeaways: Takeaways? = nil,
    qualityFlags: [QualityFlag]? = nil
  ) {
    self.id = id
    self.startedAt = startedAt
    self.endedAt = endedAt
    self.device = device
    self.sources = sources
    self.segments = segments
    self.exports = exports
    self.transcriptionRun = transcriptionRun
    self.takeaways = takeaways
    self.qualityFlags = qualityFlags
  }
}

public struct StoredSessionSummary: Identifiable, Sendable {
  public var id: String
  public var startedAt: Date
  public var endedAt: Date?
  public var transcriptPreview: String
  public var sessionPath: URL
  public var qualityFlags: [QualityFlag]

  public init(
    id: String,
    startedAt: Date,
    endedAt: Date?,
    transcriptPreview: String,
    sessionPath: URL,
    qualityFlags: [QualityFlag]
  ) {
    self.id = id
    self.startedAt = startedAt
    self.endedAt = endedAt
    self.transcriptPreview = transcriptPreview
    self.sessionPath = sessionPath
    self.qualityFlags = qualityFlags
  }
}

public enum ListenConfiguration {
  public static let appVersion = "0.1.0"
  private static let bundledModelCandidates = [
    "models/ggml-small.en.bin",
    "models/ggml-base.en.bin",
    "models/ggml-small.en-q5_1.bin",
    "models/ggml-large-v3-turbo.bin"
  ]

  public static var repositoryRoot: URL {
    if let override = ProcessInfo.processInfo.environment["LISTEN_REPO_ROOT"] {
      return URL(fileURLWithPath: override, isDirectory: true)
    }
    let fileManager = FileManager.default
    var candidate = URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
    for _ in 0..<6 {
      let marker = candidate.appendingPathComponent("native/asr/CMakeLists.txt")
      if fileManager.fileExists(atPath: marker.path) {
        return candidate
      }
      candidate.deleteLastPathComponent()
    }
    return URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
  }

  public static var defaultModelURL: URL? {
    if let override = ProcessInfo.processInfo.environment["LISTEN_MODEL_PATH"] {
      return URL(fileURLWithPath: override)
    }
    let fileManager = FileManager.default

    if let bundleResources = Bundle.main.resourceURL {
      for relativePath in bundledModelCandidates {
        let bundledPath = bundleResources.appendingPathComponent((relativePath as NSString).lastPathComponent)
        if fileManager.fileExists(atPath: bundledPath.path) {
          return bundledPath
        }
      }

      if let discovered = discoverModelFile(in: bundleResources, fileManager: fileManager) {
        return discovered
      }
    }

    for relativePath in bundledModelCandidates {
      let path = repositoryRoot.appendingPathComponent(relativePath)
      if fileManager.fileExists(atPath: path.path) {
        return path
      }
    }

    let modelsDirectory = repositoryRoot.appendingPathComponent("models", isDirectory: true)
    if let discovered = discoverModelFile(in: modelsDirectory, fileManager: fileManager) {
      return discovered
    }

    return nil
  }

  public static var preferredMacModelID: String {
    ProcessInfo.processInfo.environment["LISTEN_MAC_MODEL_ID"] ?? "ggml-small.en"
  }

  public static var asrCLIURL: URL? {
    if let override = ProcessInfo.processInfo.environment["LISTEN_ASR_CLI"] {
      return URL(fileURLWithPath: override)
    }
    if let bundledCLI = Bundle.main.resourceURL?.appendingPathComponent("listen-asr-cli"),
       FileManager.default.fileExists(atPath: bundledCLI.path) {
      return bundledCLI
    }
    let candidate = repositoryRoot.appendingPathComponent("build/native/asr/listen-asr-cli")
    return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
  }

  public static var applicationSupportDirectory: URL {
    let fileManager = FileManager.default
    let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    let appDir = base.appendingPathComponent("Listen", isDirectory: true)
    try? fileManager.createDirectory(at: appDir, withIntermediateDirectories: true)
    return appDir
  }

  public static var transcriptionChunkMs: Int {
    max(10_000, integerEnvironmentValue(named: "LISTEN_MAC_CHUNK_MS") ?? 20_000)
  }

  public static var transcriptionOverlapMs: Int {
    max(500, integerEnvironmentValue(named: "LISTEN_MAC_OVERLAP_MS") ?? 2_000)
  }

  public static var recommendedThreadCount: Int {
    let configured = integerEnvironmentValue(named: "LISTEN_MAC_THREADS")
    return max(1, configured ?? min(8, max(4, ProcessInfo.processInfo.activeProcessorCount - 2)))
  }

  private static func integerEnvironmentValue(named key: String) -> Int? {
    guard let value = ProcessInfo.processInfo.environment[key] else {
      return nil
    }
    return Int(value)
  }

  private static func discoverModelFile(in directory: URL, fileManager: FileManager) -> URL? {
    guard let files = try? fileManager.contentsOfDirectory(
      at: directory,
      includingPropertiesForKeys: nil,
      options: [.skipsHiddenFiles]
    ) else {
      return nil
    }

    let preferredPrefix = preferredMacModelID

    return files
      .filter { url in
        url.pathExtension == "bin" && url.lastPathComponent.hasPrefix("ggml")
      }
      .sorted { left, right in
        let leftPreferred = left.deletingPathExtension().lastPathComponent.hasPrefix(preferredPrefix)
        let rightPreferred = right.deletingPathExtension().lastPathComponent.hasPrefix(preferredPrefix)
        if leftPreferred != rightPreferred {
          return leftPreferred && !rightPreferred
        }
        return left.lastPathComponent < right.lastPathComponent
      }
      .first
  }
}

public func mergedSegments(_ segments: [TranscriptSegment]) -> [TranscriptSegment] {
  let ordered = segments.sorted {
    if $0.startMs != $1.startMs { return $0.startMs < $1.startMs }
    if $0.endMs != $1.endMs { return $0.endMs < $1.endMs }
    return $0.source.rawValue < $1.source.rawValue
  }

  var merged: [TranscriptSegment] = []
  for segment in ordered where !segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
    guard var previous = merged.last else {
      merged.append(segment)
      continue
    }

    if previous.source == segment.source && segment.startMs <= previous.endMs + 250 {
      let previousNorm = normalizeTranscriptText(previous.text)
      let currentNorm = normalizeTranscriptText(segment.text)
      if previousNorm == currentNorm {
        previous.endMs = max(previous.endMs, segment.endMs)
        if let left = previous.confidence, let right = segment.confidence {
          previous.confidence = (left + right) / 2
        } else {
          previous.confidence = previous.confidence ?? segment.confidence
        }
        merged[merged.count - 1] = previous
        continue
      }

      let overlapWords = longestWordOverlap(previous.text, segment.text)
      if overlapWords >= 2 {
        previous.endMs = max(previous.endMs, segment.endMs)
        previous.text = trimWordOverlap(previous.text, segment.text, overlapWords: overlapWords)
        if let left = previous.confidence, let right = segment.confidence {
          previous.confidence = (left + right) / 2
        } else {
          previous.confidence = previous.confidence ?? segment.confidence
        }
        merged[merged.count - 1] = previous
        continue
      }
    }

    merged.append(segment)
  }
  return merged
}

public func flattenTranscript(_ segments: [TranscriptSegment]) -> String {
  mergedSegments(segments)
    .map { "[\($0.source.rawValue)] \($0.text)" }
    .joined(separator: "\n")
}

public func buildExports(for session: ListenSession) -> SessionExports {
  let segments = mergedSegments(session.segments)
  let txt = flattenTranscript(segments)
  let md = renderMarkdownTranscript(for: session, segments: segments)
  let encoder = JSONEncoder()
  encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
  encoder.dateEncodingStrategy = .iso8601
  let jsonData = try? encoder.encode(ListenSession(
    id: session.id,
    startedAt: session.startedAt,
    endedAt: session.endedAt,
    device: session.device,
    sources: session.sources,
    segments: segments,
    exports: .init(),
    transcriptionRun: session.transcriptionRun,
    takeaways: session.takeaways,
    qualityFlags: session.qualityFlags
  ))

  let srt = segments.enumerated().map { index, segment in
    """
    \(index + 1)
    \(formatTimestamp(segment.startMs, separator: ",")) --> \(formatTimestamp(segment.endMs, separator: ","))
    \(segment.source == .mic ? "Me" : "System"): \(segment.text)
    """
  }.joined(separator: "\n\n")

  let vttBody = segments.map { segment in
    """
    \(formatTimestamp(segment.startMs, separator: ".")) --> \(formatTimestamp(segment.endMs, separator: "."))
    \(segment.source.rawValue): \(segment.text)
    """
  }.joined(separator: "\n\n")

  return SessionExports(
    md: md,
    txt: txt,
    json: jsonData.flatMap { String(data: $0, encoding: .utf8) },
    srt: srt,
    vtt: "WEBVTT\n\n\(vttBody)"
  )
}

private func renderMarkdownTranscript(for session: ListenSession, segments: [TranscriptSegment]) -> String {
  let startedAt = session.startedAt.formatted(date: .abbreviated, time: .shortened)
  let endedAt = session.endedAt?.formatted(date: .abbreviated, time: .shortened) ?? "In progress"
  let sources = session.sources.map(\.id.rawValue).joined(separator: ", ")
  let body = segments.map { segment in
    "- `\(formatTimestamp(segment.startMs, separator: "."))` **\(segment.source == .mic ? "Mic" : "System")**: \(segment.text)"
  }.joined(separator: "\n")

  return """
  # Listen Transcript

  - Started: \(startedAt)
  - Ended: \(endedAt)
  - Sources: \(sources.isEmpty ? "none" : sources)
  - Segments: \(segments.count)

  ## Transcript

  \(body)
  """
}

public func deriveQualityFlags(
  from segments: [TranscriptSegment],
  sources: [SourceTrack] = [],
  platform: String? = nil,
  warnings: [String] = []
) -> [QualityFlag] {
  var flags = Set<QualityFlag>()

  guard !segments.isEmpty else {
    flags.insert(.empty)
    if shouldFlagPartialCapture(platform: platform, sources: sources, warnings: warnings) {
      flags.insert(.partialCapture)
    }
    return Array(flags).sorted { $0.rawValue < $1.rawValue }
  }
  let confidences = segments.compactMap(\.confidence)
  if !confidences.isEmpty {
    let average = confidences.reduce(0, +) / Double(confidences.count)
    if average < 0.45 {
      flags.insert(.lowConfidence)
    }
  }

  if shouldFlagPartialCapture(platform: platform, sources: sources, warnings: warnings) {
    flags.insert(.partialCapture)
  }

  return Array(flags).sorted { $0.rawValue < $1.rawValue }
}

private func shouldFlagPartialCapture(platform: String?, sources: [SourceTrack], warnings: [String]) -> Bool {
  let mentionsSystemAudioProblem = warnings.contains { warning in
    warning.localizedCaseInsensitiveContains("system audio")
      || warning.localizedCaseInsensitiveContains("Mac audio")
  }

  let hasMic = sources.contains { $0.id == .mic }
  let hasSystem = sources.contains { $0.id == .system }
  let shouldExpectSystemAudio = platform == "mac" && hasMic

  return mentionsSystemAudioProblem || (shouldExpectSystemAudio && !hasSystem)
}

extension RecorderError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case let .permissionDenied(message), let .startFailed(message), let .unavailable(message):
      return message
    }
  }
}

extension RecorderCoordinatorError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .noActiveSession:
      return "There is no active recording session."
    case let .captureFailed(message):
      return message
    }
  }
}

extension SessionStoreError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case let .open(message), let .prepare(message), let .write(message):
      return message
    }
  }
}

extension TranscriptionServiceError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case let .missingCLI(message), let .failed(message):
      return message
    }
  }
}

extension AppViewModelError: LocalizedError {
  public var errorDescription: String? {
    switch self {
    case .noCapturedAudio:
      return "No audio was captured for this session."
    }
  }
}

public func formatTimestamp(_ milliseconds: Int, separator: Character) -> String {
  let clamped = max(0, milliseconds)
  let hours = clamped / 3_600_000
  let minutes = (clamped % 3_600_000) / 60_000
  let seconds = (clamped % 60_000) / 1_000
  let millis = clamped % 1_000
  return String(format: "%02d:%02d:%02d%@%03d", hours, minutes, seconds, String(separator), millis)
}

private func normalizeTranscriptText(_ value: String) -> String {
  value
    .lowercased()
    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    .trimmingCharacters(in: .whitespacesAndNewlines)
}

private func longestWordOverlap(_ left: String, _ right: String) -> Int {
  let leftWords = normalizeTranscriptText(left).split(separator: " ")
  let rightWords = normalizeTranscriptText(right).split(separator: " ")
  let maxCount = min(leftWords.count, rightWords.count)

  guard maxCount > 0 else {
    return 0
  }

  for count in stride(from: maxCount, through: 1, by: -1) {
    if leftWords.suffix(count).elementsEqual(rightWords.prefix(count)) {
      return count
    }
  }

  return 0
}

private func trimWordOverlap(_ left: String, _ right: String, overlapWords: Int) -> String {
  let rightWords = right
    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    .trimmingCharacters(in: .whitespacesAndNewlines)
    .split(separator: " ")
    .dropFirst(overlapWords)

  if rightWords.isEmpty {
    return left
  }

  return "\(left) \(rightWords.joined(separator: " "))"
    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    .trimmingCharacters(in: .whitespacesAndNewlines)
}
