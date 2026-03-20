import Foundation

public final class AudioNormalizer: @unchecked Sendable {
  public init() {}

  public func normalizeToMono16k(inputURL: URL, outputURL: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/afconvert")
    process.arguments = [
      inputURL.path,
      "-o", outputURL.path,
      "-f", "WAVE",
      "-d", "LEI16@16000",
      "-c", "1",
      "--mix"
    ]

    let stderrPipe = Pipe()
    process.standardError = stderrPipe
    try process.run()
    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
      let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
      let message = String(data: data, encoding: .utf8) ?? "Unknown afconvert error."
      throw AudioNormalizerError.failed(message)
    }
  }
}

public enum AudioNormalizerError: Error {
  case failed(String)
}

