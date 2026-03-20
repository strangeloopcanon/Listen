import Foundation
import ListenMacCore

@main
struct ListenMacDiagnostics {
  static func main() throws {
    try mergedSegmentsCombinesNearDuplicateChunks()
    try sessionStoreWritesTranscriptExports()
    try configurationFallsBackToBaseModelWhenSmallIsMissing()
    print("ListenMacDiagnostics: all checks passed")
  }

  private static func mergedSegmentsCombinesNearDuplicateChunks() throws {
    let merged = mergedSegments([
      TranscriptSegment(source: .mic, startMs: 0, endMs: 1_000, text: "hello there"),
      TranscriptSegment(source: .mic, startMs: 900, endMs: 1_800, text: "hello there again")
    ])

    guard merged.count == 1, merged[0].text.contains("again") else {
      throw DiagnosticError.failed("mergedSegments did not combine overlapping chunks")
    }
  }

  private static func sessionStoreWritesTranscriptExports() throws {
    let tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let store = try SessionStore(baseDirectory: tempDirectory)
    let session = ListenSession(
      id: UUID().uuidString,
      startedAt: Date(timeIntervalSince1970: 1_710_691_200),
      device: SessionDevice(platform: "mac", model: "Diagnostic", appVersion: "0.1.0"),
      segments: [TranscriptSegment(source: .system, startMs: 0, endMs: 500, text: "hello world")],
      exports: SessionExports(
        md: "# Listen Transcript",
        txt: "hello world",
        json: "{\"segments\":[]}",
        srt: "1\n00:00:00,000 --> 00:00:00,500\nSystem: hello world",
        vtt: "WEBVTT\n\n00:00:00.000 --> 00:00:00.500\nsystem: hello world"
      ),
      transcriptionRun: TranscriptionRun(
        modelName: "ggml-small.en.bin",
        chunkMs: 20_000,
        overlapMs: 2_000,
        sourceRuns: [
          TranscriptionSourceRun(
            source: .system,
            audioDurationMs: 500,
            wallTimeMs: 120,
            peakRssBytes: 1_024,
            segmentCount: 1
          )
        ],
        totalWallTimeMs: 120
      )
    )

    try store.save(session: session)

    let sessionDirectory = store.sessionDirectory(id: session.id)
    let expectedFiles = ["transcript.txt", "transcript.json", "transcript.srt", "transcript.vtt"]
    for file in expectedFiles {
      let path = sessionDirectory.appendingPathComponent(file).path
      guard FileManager.default.fileExists(atPath: path) else {
        throw DiagnosticError.failed("missing export file \(file)")
      }
    }

    guard FileManager.default.fileExists(atPath: store.preferredTranscriptMarkdownURL(for: session).path) else {
      throw DiagnosticError.failed("missing timestamped markdown transcript")
    }

    let restored = try store.loadSession(id: session.id)
    guard restored.exports.txt == nil, restored.transcriptionRun?.modelName == "ggml-small.en.bin" else {
      throw DiagnosticError.failed("session.json storage payload did not match expectations")
    }
  }

  private static func configurationFallsBackToBaseModelWhenSmallIsMissing() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("native/asr"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: root.appendingPathComponent("models"), withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: root.appendingPathComponent("native/asr/CMakeLists.txt").path, contents: Data())
    FileManager.default.createFile(atPath: root.appendingPathComponent("models/ggml-base.en.bin").path, contents: Data())

    let previousRepoRoot = ProcessInfo.processInfo.environment["LISTEN_REPO_ROOT"]
    setenv("LISTEN_REPO_ROOT", root.path, 1)
    defer {
      if let previousRepoRoot {
        setenv("LISTEN_REPO_ROOT", previousRepoRoot, 1)
      } else {
        unsetenv("LISTEN_REPO_ROOT")
      }
    }

    guard ListenConfiguration.defaultModelURL?.lastPathComponent == "ggml-base.en.bin" else {
      throw DiagnosticError.failed("model fallback did not pick ggml-base.en.bin")
    }
  }
}

private enum DiagnosticError: Error, LocalizedError {
  case failed(String)

  var errorDescription: String? {
    switch self {
    case let .failed(message):
      return message
    }
  }
}
