import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation

public enum SystemAudioCaptureState: String, Sendable {
  case unavailable
  case checking
  case active
  case silent
}

public struct SystemAudioCaptureStatus: Sendable {
  public var state: SystemAudioCaptureState
  public var peakLevel: Float
  public var hadFrames: Bool

  public init(state: SystemAudioCaptureState, peakLevel: Float, hadFrames: Bool) {
    self.state = state
    self.peakLevel = peakLevel
    self.hadFrames = hadFrames
  }
}

public final class SystemAudioRecorder: CaptureRecorder, @unchecked Sendable {
  public let sourceKind: SourceKind = .system

  public var isAvailable: Bool {
    if #available(macOS 14.2, *) {
      return true
    }
    return false
  }

  public var onError: (@Sendable (String) -> Void)?
  public var onStatusChange: (@Sendable (SystemAudioCaptureStatus) -> Void)?

  private let ioQueue = DispatchQueue(label: "listen.system-audio.io", qos: .userInitiated)
  private var captureSession: (any SystemAudioCaptureSession)?

  public init() {}

  public func start(outputURL: URL) throws {
    guard captureSession == nil else { return }
    guard #available(macOS 14.2, *) else {
      throw RecorderError.unavailable("System audio capture requires macOS 14.2 or newer.")
    }

    onStatusChange?(SystemAudioCaptureStatus(state: .checking, peakLevel: 0, hadFrames: false))

    let session = CoreAudioTapSession(
      outputURL: outputURL,
      ioQueue: ioQueue,
      onStatusChange: onStatusChange
    )
    do {
      try session.start()
      captureSession = session
    } catch {
      try? session.invalidate(removeOutput: true)
      throw error
    }
  }

  public func stop() async throws -> CaptureArtifact? {
    guard let captureSession else {
      return nil
    }

    self.captureSession = nil

    do {
      return try captureSession.stop()
    } catch {
      onError?("System audio capture stopped: \(error.localizedDescription)")
      throw error
    }
  }
}

private protocol SystemAudioCaptureSession: AnyObject {
  func stop() throws -> CaptureArtifact?
  func invalidate(removeOutput: Bool) throws
}

@available(macOS 14.2, *)
private final class CoreAudioTapSession: SystemAudioCaptureSession {
  private enum Constants {
    static let audibleThreshold: Float = 0.003
    static let peakStride = 16
  }

  private let outputURL: URL
  private let ioQueue: DispatchQueue
  private let onStatusChange: (@Sendable (SystemAudioCaptureStatus) -> Void)?

  private var tapID: AudioObjectID = .unknown
  private var aggregateDeviceID: AudioObjectID = .unknown
  private var ioProcID: AudioDeviceIOProcID?
  private var audioFile: AVAudioFile?
  private var audioFormat: AVAudioFormat?
  private var sampleRateHz: Int = 48_000
  private var channels: Int = 2
  private var frameCount: AVAudioFramePosition = 0
  private var peakLevel: Float = 0
  private var hadAudibleSignal = false
  private var lastStatus: SystemAudioCaptureState = .checking
  private var lastReportedHadFrames = false
  private var lastReportedPeakLevel: Float = 0

  init(
    outputURL: URL,
    ioQueue: DispatchQueue,
    onStatusChange: (@Sendable (SystemAudioCaptureStatus) -> Void)?
  ) {
    self.outputURL = outputURL
    self.ioQueue = ioQueue
    self.onStatusChange = onStatusChange
  }

  deinit {
    try? invalidate(removeOutput: false)
  }

  func start() throws {
    try FileManager.default.createDirectory(
      at: outputURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try? FileManager.default.removeItem(at: outputURL)

    let currentProcessObjectID = try AudioObjectID.translatePIDToProcessObjectID(
      pid: ProcessInfo.processInfo.processIdentifier
    )

    let tapDescription = CATapDescription(stereoGlobalTapButExcludeProcesses: [currentProcessObjectID])
    tapDescription.uuid = UUID()
    tapDescription.name = "Listen System Audio"
    tapDescription.muteBehavior = CATapMuteBehavior(rawValue: 0) ?? .init(rawValue: 0)!
    tapDescription.isPrivate = true

    try checkStatus(
      AudioHardwareCreateProcessTap(tapDescription, &tapID),
      "Unable to create the system audio tap. macOS may still need Audio Capture permission."
    )

    let outputDeviceID = try AudioObjectID.readDefaultSystemOutputDevice()
    let outputDeviceUID = try outputDeviceID.readString(kAudioDevicePropertyDeviceUID)
    let aggregateUID = "listen.aggregate.\(UUID().uuidString.lowercased())"

    let aggregateDescription: [String: Any] = [
      kAudioAggregateDeviceNameKey: "Listen System Audio",
      kAudioAggregateDeviceUIDKey: aggregateUID,
      kAudioAggregateDeviceMainSubDeviceKey: outputDeviceUID,
      kAudioAggregateDeviceIsPrivateKey: true,
      kAudioAggregateDeviceIsStackedKey: false,
      kAudioAggregateDeviceTapAutoStartKey: true,
      kAudioAggregateDeviceSubDeviceListKey: [
        [
          kAudioSubDeviceUIDKey: outputDeviceUID
        ]
      ],
      kAudioAggregateDeviceTapListKey: [
        [
          kAudioSubTapUIDKey: tapDescription.uuid.uuidString,
          kAudioSubTapDriftCompensationKey: true
        ]
      ]
    ]

    try checkStatus(
      AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &aggregateDeviceID),
      "Unable to create the audio capture device for system playback."
    )

    var streamDescription = try tapID.read(kAudioTapPropertyFormat, defaultValue: AudioStreamBasicDescription())
    guard let audioFormat = AVAudioFormat(streamDescription: &streamDescription) else {
      throw RecorderError.startFailed("Unable to build an audio format for system playback capture.")
    }

    let settings: [String: Any] = [
      AVFormatIDKey: streamDescription.mFormatID,
      AVSampleRateKey: audioFormat.sampleRate,
      AVNumberOfChannelsKey: audioFormat.channelCount
    ]

    self.audioFormat = audioFormat
    self.audioFile = try AVAudioFile(
      forWriting: outputURL,
      settings: settings,
      commonFormat: .pcmFormatFloat32,
      interleaved: audioFormat.isInterleaved
    )
    sampleRateHz = Int(audioFormat.sampleRate.rounded())
    channels = Int(audioFormat.channelCount)

    var createdIOProcID: AudioDeviceIOProcID?
    let queue = ioQueue
    let deviceID = aggregateDeviceID

    let status = AudioDeviceCreateIOProcIDWithBlock(&createdIOProcID, deviceID, queue) {
      [weak self] _, inputData, _, _, _ in
      self?.handleIO(inputData: inputData)
    }
    try checkStatus(status, "Unable to attach the system audio capture callback.")

    ioProcID = createdIOProcID

    do {
      try checkStatus(
        AudioDeviceStart(deviceID, createdIOProcID),
        "Unable to start system audio capture."
      )
    } catch {
      try invalidate(removeOutput: true)
      throw error
    }
  }

  func stop() throws -> CaptureArtifact? {
    if aggregateDeviceID.isValid, let ioProcID {
      let stopStatus = AudioDeviceStop(aggregateDeviceID, ioProcID)
      if stopStatus != noErr {
        throw RecorderError.startFailed("Unable to stop system audio capture (\(stopStatus)).")
      }
    }

    ioQueue.sync {
      audioFile = nil
      audioFormat = nil
    }

    try invalidate(removeOutput: false)

    guard frameCount > 0 else {
      try? FileManager.default.removeItem(at: outputURL)
      return nil
    }

    return CaptureArtifact(
      source: .system,
      rawURL: outputURL,
      sampleRateHz: sampleRateHz,
      channels: channels,
      offsetMs: 0,
      diagnostics: .init(
        hadFrames: frameCount > 0,
        hadAudibleSignal: hadAudibleSignal,
        peakLevel: peakLevel
      )
    )
  }

  func invalidate(removeOutput: Bool) throws {
    var firstError: Error?

    if aggregateDeviceID.isValid, let ioProcID {
      let status = AudioDeviceDestroyIOProcID(aggregateDeviceID, ioProcID)
      if status != noErr && firstError == nil {
        firstError = RecorderError.startFailed("Unable to destroy the system audio callback (\(status)).")
      }
      self.ioProcID = nil
    }

    if aggregateDeviceID.isValid {
      let status = AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
      if status != noErr && firstError == nil {
        firstError = RecorderError.startFailed("Unable to destroy the system audio capture device (\(status)).")
      }
      aggregateDeviceID = .unknown
    }

    if tapID.isValid {
      let status = AudioHardwareDestroyProcessTap(tapID)
      if status != noErr && firstError == nil {
        firstError = RecorderError.startFailed("Unable to destroy the system audio tap (\(status)).")
      }
      tapID = .unknown
    }

    audioFile = nil
    audioFormat = nil

    if removeOutput {
      try? FileManager.default.removeItem(at: outputURL)
    }

    if let firstError {
      throw firstError
    }
  }

  private func handleIO(inputData: UnsafePointer<AudioBufferList>?) {
    guard
      let inputData,
      let audioFormat,
      let audioFile
    else {
      return
    }

    do {
      let currentPeak = peakMagnitude(in: inputData)
      peakLevel = max(peakLevel, currentPeak)
      let currentState: SystemAudioCaptureState = currentPeak >= Constants.audibleThreshold ? .active : .silent
      if currentState == .active {
        hadAudibleSignal = true
      }
      publishStatusIfNeeded(state: currentState, peakLevel: currentPeak, hadFrames: true)

      guard let buffer = AVAudioPCMBuffer(
        pcmFormat: audioFormat,
        bufferListNoCopy: UnsafeMutablePointer(mutating: inputData),
        deallocator: nil
      ) else {
        throw RecorderError.startFailed("Unable to create a PCM buffer for system audio capture.")
      }

      try audioFile.write(from: buffer)
      frameCount += AVAudioFramePosition(buffer.frameLength)
    } catch {
      // The recorder surfaces stop-time failures through the stop() path.
    }
  }

  private func publishStatusIfNeeded(state: SystemAudioCaptureState, peakLevel: Float, hadFrames: Bool) {
    guard
      state != lastStatus ||
      hadFrames != lastReportedHadFrames ||
      abs(peakLevel - lastReportedPeakLevel) >= 0.01
    else {
      return
    }
    lastStatus = state
    lastReportedHadFrames = hadFrames
    lastReportedPeakLevel = peakLevel
    onStatusChange?(SystemAudioCaptureStatus(state: state, peakLevel: peakLevel, hadFrames: hadFrames))
  }

  private func peakMagnitude(in inputData: UnsafePointer<AudioBufferList>) -> Float {
    let bufferList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
    var peak: Float = 0

    for buffer in bufferList {
      guard let mData = buffer.mData else { continue }
      let sampleCount = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
      guard sampleCount > 0 else { continue }
      let samples = mData.assumingMemoryBound(to: Float.self)
      var index = 0
      while index < sampleCount {
        peak = max(peak, abs(samples[index]))
        index += Constants.peakStride
      }
    }

    return peak
  }
}

private func checkStatus(_ status: OSStatus, _ message: String) throws {
  guard status == noErr else {
    throw RecorderError.startFailed("\(message) (OSStatus \(status))")
  }
}

private extension AudioObjectID {
  static let system = AudioObjectID(kAudioObjectSystemObject)
  static let unknown = kAudioObjectUnknown

  var isValid: Bool { self != .unknown }

  static func readDefaultSystemOutputDevice() throws -> AudioDeviceID {
    try system.read(kAudioHardwarePropertyDefaultSystemOutputDevice, defaultValue: AudioDeviceID.unknown)
  }

  static func translatePIDToProcessObjectID(pid: pid_t) throws -> AudioObjectID {
    let processObject = try system.read(
      kAudioHardwarePropertyTranslatePIDToProcessObject,
      defaultValue: AudioObjectID.unknown,
      qualifier: pid
    )

    guard processObject.isValid else {
      throw RecorderError.unavailable("Unable to find the Core Audio process object for Listen.")
    }

    return processObject
  }

  func readString(_ selector: AudioObjectPropertySelector) throws -> String {
    try read(selector, defaultValue: "" as CFString) as String
  }

  func read<T, Q>(_ selector: AudioObjectPropertySelector, defaultValue: T, qualifier: Q) throws -> T {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var qualifier = qualifier
    var dataSize = UInt32(MemoryLayout<T>.size)
    var value = defaultValue

    let status = withUnsafeMutablePointer(to: &qualifier) { qualifierPointer in
      withUnsafeMutablePointer(to: &value) { valuePointer in
        AudioObjectGetPropertyData(
          self,
          &address,
          UInt32(MemoryLayout<Q>.size),
          qualifierPointer,
          &dataSize,
          valuePointer
        )
      }
    }

    try checkStatus(status, "Unable to read Core Audio property \(selector)")
    return value
  }

  func read<T>(_ selector: AudioObjectPropertySelector, defaultValue: T) throws -> T {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    var dataSize = UInt32(MemoryLayout<T>.size)
    var value = defaultValue

    let status = withUnsafeMutablePointer(to: &value) { valuePointer in
      AudioObjectGetPropertyData(self, &address, 0, nil, &dataSize, valuePointer)
    }

    try checkStatus(status, "Unable to read Core Audio property \(selector)")
    return value
  }
}
