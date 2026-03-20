import AVFoundation
import Foundation

public struct CaptureArtifact: Sendable {
  public struct Diagnostics: Sendable {
    public var hadFrames: Bool
    public var hadAudibleSignal: Bool
    public var peakLevel: Float

    public init(hadFrames: Bool, hadAudibleSignal: Bool, peakLevel: Float) {
      self.hadFrames = hadFrames
      self.hadAudibleSignal = hadAudibleSignal
      self.peakLevel = peakLevel
    }
  }

  public var source: SourceKind
  public var rawURL: URL
  public var sampleRateHz: Int
  public var channels: Int
  public var offsetMs: Int
  public var diagnostics: Diagnostics?

  public init(
    source: SourceKind,
    rawURL: URL,
    sampleRateHz: Int,
    channels: Int,
    offsetMs: Int,
    diagnostics: Diagnostics? = nil
  ) {
    self.source = source
    self.rawURL = rawURL
    self.sampleRateHz = sampleRateHz
    self.channels = channels
    self.offsetMs = offsetMs
    self.diagnostics = diagnostics
  }
}

public protocol CaptureRecorder: Sendable {
  var sourceKind: SourceKind { get }
  var isAvailable: Bool { get }
  func start(outputURL: URL) throws
  func stop() async throws -> CaptureArtifact?
}

public struct RotatedChunk: Sendable {
  public let url: URL
  public let source: SourceKind
  public let offsetMs: Int
}

public final class MicrophoneRecorder: NSObject, CaptureRecorder, AVAudioRecorderDelegate, @unchecked Sendable {
  public let sourceKind: SourceKind = .mic
  public let isAvailable: Bool = true

  public var onError: (@Sendable (String) -> Void)?

  private var recorder: AVAudioRecorder?
  private var outputURL: URL?
  private var sessionDirectory: URL?
  private var chunkIndex: Int = 0
  private var chunkStartDate: Date = Date()
  private var recordingStartDate: Date = Date()
  public private(set) var completedChunkURLs: [URL] = []
  private var isRotating = false

  nonisolated(unsafe) private static let recordingSettings: [String: Any] = [
    AVFormatIDKey: kAudioFormatLinearPCM,
    AVSampleRateKey: 44_100,
    AVNumberOfChannelsKey: 1,
    AVLinearPCMBitDepthKey: 16,
    AVLinearPCMIsBigEndianKey: false,
    AVLinearPCMIsFloatKey: false,
    AVLinearPCMIsNonInterleaved: false
  ]

  public func start(outputURL: URL) throws {
    guard MicrophonePermissionGate.ensureAccess() else {
      throw RecorderError.permissionDenied("Microphone permission was denied.")
    }

    sessionDirectory = outputURL.deletingLastPathComponent()
    self.outputURL = outputURL
    chunkIndex = 0
    completedChunkURLs = []
    let now = Date()
    chunkStartDate = now
    recordingStartDate = now

    let chunkURL = chunkFileURL(index: 0)
    recorder = try AVAudioRecorder(url: chunkURL, settings: Self.recordingSettings)
    recorder?.delegate = self
    recorder?.isMeteringEnabled = true
    guard recorder?.record() == true else {
      throw RecorderError.startFailed("AVAudioRecorder failed to start.")
    }
  }

  public func rotateChunk() throws -> RotatedChunk? {
    guard let recorder, recorder.isRecording else { return nil }

    let completedURL = recorder.url
    let offsetMs = Int(chunkStartDate.timeIntervalSince(recordingStartDate) * 1000)

    isRotating = true
    recorder.stop()
    isRotating = false
    completedChunkURLs.append(completedURL)

    chunkIndex += 1
    let nextURL = chunkFileURL(index: chunkIndex)
    chunkStartDate = Date()

    let newRecorder = try AVAudioRecorder(url: nextURL, settings: Self.recordingSettings)
    newRecorder.delegate = self
    newRecorder.isMeteringEnabled = true
    guard newRecorder.record() else {
      self.recorder = nil
      throw RecorderError.startFailed("AVAudioRecorder failed to restart after chunk rotation.")
    }
    self.recorder = newRecorder

    return RotatedChunk(url: completedURL, source: .mic, offsetMs: offsetMs)
  }

  public func stop() async throws -> CaptureArtifact? {
    guard let recorder, let outputURL else {
      return nil
    }

    let finalChunkURL = recorder.url
    isRotating = true
    recorder.stop()
    isRotating = false
    self.recorder = nil
    completedChunkURLs.append(finalChunkURL)

    if completedChunkURLs.count == 1 {
      try FileManager.default.moveItem(at: completedChunkURLs[0], to: outputURL)
    } else {
      try concatenateChunks(to: outputURL)
    }

    let artifact = CaptureArtifact(source: .mic, rawURL: outputURL, sampleRateHz: 44_100, channels: 1, offsetMs: 0)
    self.outputURL = nil
    self.sessionDirectory = nil
    return artifact
  }

  public var finalChunkOffsetMs: Int {
    Int(chunkStartDate.timeIntervalSince(recordingStartDate) * 1000)
  }

  public var finalChunkURL: URL? {
    recorder?.url
  }

  public func cleanupChunkFiles() {
    for url in completedChunkURLs {
      try? FileManager.default.removeItem(at: url)
    }
    completedChunkURLs = []
  }

  // MARK: - AVAudioRecorderDelegate

  public func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
    guard !isRotating else { return }
    if !flag {
      onError?("Microphone recording was interrupted by the system.")
    }
  }

  // MARK: - Private

  private func chunkFileURL(index: Int) -> URL {
    sessionDirectory!.appendingPathComponent("mic-chunk-\(index).wav")
  }

  private func concatenateChunks(to outputURL: URL) throws {
    guard let firstURL = completedChunkURLs.first else { return }

    let firstFile = try AVAudioFile(forReading: firstURL)
    let outputFile = try AVAudioFile(forWriting: outputURL, settings: firstFile.fileFormat.settings)

    for chunkURL in completedChunkURLs {
      let inputFile = try AVAudioFile(forReading: chunkURL)
      let frameCount = AVAudioFrameCount(inputFile.length)
      guard frameCount > 0 else { continue }
      guard let buffer = AVAudioPCMBuffer(pcmFormat: inputFile.processingFormat, frameCapacity: frameCount) else {
        continue
      }
      try inputFile.read(into: buffer)
      try outputFile.write(from: buffer)
    }
  }
}

enum MicrophonePermissionGate {
  static func ensureAccess() -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
      return true
    case .notDetermined:
      let semaphore = DispatchSemaphore(value: 0)
      let result = PermissionResultBox()
      AVCaptureDevice.requestAccess(for: .audio) { allowed in
        result.value = allowed
        semaphore.signal()
      }
      semaphore.wait()
      return result.value
    default:
      return false
    }
  }
}

private final class PermissionResultBox: @unchecked Sendable {
  var value: Bool = false
}

public enum RecorderError: Error {
  case permissionDenied(String)
  case startFailed(String)
  case unavailable(String)
}
