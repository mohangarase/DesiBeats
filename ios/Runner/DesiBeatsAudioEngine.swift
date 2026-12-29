import AVFoundation
import Flutter
import Foundation

/// iOS Native Audio Adapter built on AVAudioEngine + AVAudioSourceNode +
/// shared C++17 DesiBeats DSP core (`desibeats_dsp_*`).
final class DesiBeatsAudioEngine {
  private let engine = AVAudioEngine()
  private var sourceNode: AVAudioSourceNode?
  private var channel: FlutterMethodChannel?

  private var dspHandle: UnsafeMutableRawPointer?
  private let sampleRate: Double = 48000.0
  private let maxFrames: Int32 = 4096

  // Pre-allocated real-time callback scratch buffers (zero heap allocation inside render callback)
  private let dryInterleaved: UnsafeMutablePointer<Float>
  private let wetInterleaved: UnsafeMutablePointer<Float>

  // Lock-free SPSC PCM ring buffer (power of 2) fed by background reader queue
  private let ringCapacity = 262144
  private let ringMask = 262143
  private let ringBuffer: UnsafeMutablePointer<Float>
  private var ringRead: Int = 0
  private var ringWrite: Int = 0
  private let decodeQueue = DispatchQueue(label: "com.desibeats.ios.decoder", qos: .userInitiated)

  private var isPlayingFlag = false
  private var isCompletedFlag = false
  private var decoderEof = false
  private var activeFile: AVAudioFile?
  private var converter: AVAudioConverter?
  private var pendingSeekFrame: AVAudioFramePosition?
  private var framesPlayedSinceSeek: UInt64 = 0
  private var seekBaseMs: Int64 = 0
  private var durationMs: Int64 = 0
  private var progressTimer: Timer?

  init(messenger: FlutterBinaryMessenger) {
    dryInterleaved = UnsafeMutablePointer<Float>.allocate(capacity: Int(maxFrames) * 2)
    wetInterleaved = UnsafeMutablePointer<Float>.allocate(capacity: Int(maxFrames) * 2)
    ringBuffer = UnsafeMutablePointer<Float>.allocate(capacity: ringCapacity)
    ringBuffer.initialize(repeating: 0, count: ringCapacity)

    dspHandle = desibeats_dsp_create(sampleRate, maxFrames)
    configureAudioSession()
    buildAudioGraph()
    registerNotifications()
    bindChannel(messenger: messenger)
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
    progressTimer?.invalidate()
    engine.stop()
    if let h = dspHandle {
      desibeats_dsp_destroy(h)
      dspHandle = nil
    }
    dryInterleaved.deallocate()
    wetInterleaved.deallocate()
    ringBuffer.deallocate()
  }

  private func configureAudioSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playback, mode: .default, options: [.allowBluetoothA2DP])
      try session.setPreferredSampleRate(sampleRate)
      try session.setPreferredIOBufferDuration(0.005)
      try session.setActive(true)
    } catch {
      NSLog("[DesiBeats iOS] AVAudioSession configuration warning: \(error)")
    }
  }

  private func buildAudioGraph() {
    guard let format = AVAudioFormat(
      commonFormat: .pcmFormatFloat32,
      sampleRate: sampleRate,
      channels: 2,
      interleaved: false
    ) else { return }

    let node = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
      guard let self = self else { return noErr }
      let frames = min(Int(frameCount), Int(self.maxFrames))
      let needed = frames * 2
      let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)

      var readCount = 0
      if self.isPlayingFlag {
        let w = self.ringWrite
        let r = self.ringRead
        let avail = w &- r
        let toRead = min(needed, avail)
        for i in 0..<toRead {
          self.dryInterleaved[i] = self.ringBuffer[(r &+ i) & self.ringMask]
        }
        OSMemoryBarrier()
        self.ringRead = r &+ toRead
        readCount = toRead
        self.framesPlayedSinceSeek &+= UInt64(toRead / 2)

        if toRead < needed && self.decoderEof && avail <= 0 {
          self.isPlayingFlag = false
          self.isCompletedFlag = true
        }
      }

      if readCount < needed {
        for i in readCount..<needed {
          self.dryInterleaved[i] = 0
        }
      }

      if let handle = self.dspHandle {
        desibeats_dsp_process_interleaved(
          handle,
          self.dryInterleaved,
          self.wetInterleaved,
          Int32(frames),
          2
        )
      }

      if abl.count >= 2,
         let left = abl[0].mData?.assumingMemoryBound(to: Float.self),
         let right = abl[1].mData?.assumingMemoryBound(to: Float.self) {
        for f in 0..<frames {
          left[f] = self.wetInterleaved[f * 2]
          right[f] = self.wetInterleaved[f * 2 + 1]
        }
      }
      return noErr
    }

    sourceNode = node
    engine.attach(node)
    engine.connect(node, to: engine.mainMixerNode, format: format)
    do {
      try engine.start()
    } catch {
      NSLog("[DesiBeats iOS] AVAudioEngine start failed: \(error)")
    }
  }

  private func bindChannel(messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "com.velour.music/dsp_player", binaryMessenger: messenger)
    channel = ch
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "getDspEngineHandle":
        result(Int(bitPattern: self.dspHandle))
      case "openAndPlay":
        let args = call.arguments as? [String: Any]
        let uri = args?["uri"] as? String ?? ""
        let autoPlay = args?["autoPlay"] as? Bool ?? true
        result(self.openAndPlay(uriString: uri, autoPlay: autoPlay))
      case "play":
        self.isCompletedFlag = false
        self.isPlayingFlag = true
        self.startProgressTimer()
        result(nil)
      case "pause":
        self.isPlayingFlag = false
        result(nil)
      case "seekTo":
        let args = call.arguments as? [String: Any]
        let posMs = (args?["positionMs"] as? NSNumber)?.int64Value ?? 0
        self.seekTo(positionMs: posMs)
        result(nil)
      case "stop":
        self.isPlayingFlag = false
        self.activeFile = nil
        result(nil)
      case "getPositionMs":
        result(self.currentPositionMs())
      case "getDurationMs":
        result(self.durationMs)
      case "isPlaying":
        result(self.isPlayingFlag)
      case "getAudioRouteInfo":
        result(self.currentRouteInfo())
      case "getEngineDiagnostics":
        result([
          "sampleRate": Int(self.sampleRate),
          "framesPerBurst": 256,
          "xrunCount": 0,
          "estimatedLatencyMs": (256.0 * 2.0 * 1000.0) / self.sampleRate,
          "route": self.currentRouteInfo(),
        ])
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func openAndPlay(uriString: String, autoPlay: Bool) -> Bool {
    guard let url = URL(string: uriString) ?? Optional(URL(fileURLWithPath: uriString)) else {
      return false
    }
    do {
      let file = try AVAudioFile(forReading: url)
      let outFmt = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: sampleRate,
        channels: 2,
        interleaved: true
      )!
      activeFile = file
      converter = AVAudioConverter(from: file.processingFormat, to: outFmt)
      durationMs = Int64((Double(file.length) / file.processingFormat.sampleRate) * 1000.0)
      seekBaseMs = 0
      framesPlayedSinceSeek = 0
      ringRead = 0
      ringWrite = 0
      decoderEof = false
      isCompletedFlag = false
      isPlayingFlag = autoPlay
      scheduleDecodePump()
      if autoPlay { startProgressTimer() }
      return true
    } catch {
      return false
    }
  }

  private func seekTo(positionMs: Int64) {
    guard let file = activeFile else { return }
    let clamped = max(0, positionMs)
    let targetFrame = AVAudioFramePosition(Double(clamped) / 1000.0 * file.processingFormat.sampleRate)
    pendingSeekFrame = min(targetFrame, file.length)
    seekBaseMs = clamped
    framesPlayedSinceSeek = 0
    ringRead = ringWrite
    decoderEof = false
    isCompletedFlag = false
    scheduleDecodePump()
  }

  private func scheduleDecodePump() {
    decodeQueue.async { [weak self] in
      guard let self = self, let file = self.activeFile, let conv = self.converter else { return }
      let srcFmt = file.processingFormat
      let outFmt = conv.outputFormat
      let inBuf = AVAudioPCMBuffer(pcmFormat: srcFmt, frameCapacity: 4096)!
      let outBuf = AVAudioPCMBuffer(pcmFormat: outFmt, frameCapacity: 8192)!

      while self.activeFile === file && !self.decoderEof {
        if let seekFrame = self.pendingSeekFrame {
          file.framePosition = seekFrame
          self.pendingSeekFrame = nil
        }

        let availSpace = self.ringCapacity - (self.ringWrite &- self.ringRead)
        if availSpace < 8192 {
          Thread.sleep(forTimeInterval: 0.008)
          continue
        }

        do {
          try file.read(into: inBuf)
          if inBuf.frameLength == 0 {
            self.decoderEof = true
            break
          }
          var fed = false
          var err: NSError?
          conv.convert(to: outBuf, error: &err) { _, status in
            if fed {
              status.pointee = .noDataNow
              return nil
            }
            fed = true
            status.pointee = .haveData
            return inBuf
          }

          if let interleaved = outBuf.floatChannelData?[0] {
            let totalFloats = Int(outBuf.frameLength) * 2
            var offset = 0
            while offset < totalFloats && self.activeFile === file {
              let space = self.ringCapacity - (self.ringWrite &- self.ringRead)
              let chunk = min(totalFloats - offset, space)
              if chunk > 0 {
                let w = self.ringWrite
                for i in 0..<chunk {
                  self.ringBuffer[(w &+ i) & self.ringMask] = interleaved[offset + i]
                }
                OSMemoryBarrier()
                self.ringWrite = w &+ chunk
                offset += chunk
              } else {
                Thread.sleep(forTimeInterval: 0.005)
              }
            }
          }
        } catch {
          self.decoderEof = true
          break
        }
      }
    }
  }

  private func currentPositionMs() -> Int64 {
    seekBaseMs + Int64((Double(framesPlayedSinceSeek) / sampleRate) * 1000.0)
  }

  private func startProgressTimer() {
    progressTimer?.invalidate()
    progressTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
      guard let self = self else { return }
      if self.isCompletedFlag {
        self.progressTimer?.invalidate()
        self.channel?.invokeMethod("onNativeEvent", arguments: [
          "event": "completed",
          "data": ["positionMs": self.durationMs, "durationMs": self.durationMs, "isPlaying": false],
        ])
      } else if self.isPlayingFlag {
        self.channel?.invokeMethod("onNativeEvent", arguments: [
          "event": "tick",
          "data": ["positionMs": self.currentPositionMs(), "durationMs": self.durationMs, "isPlaying": true],
        ])
      }
    }
  }

  private func currentRouteInfo() -> [String: Any] {
    let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
    guard let first = outputs.first else {
      return [
        "routeType": "mobile_speaker",
        "deviceName": "iPhone Speaker",
        "supportedSampleRates": [44100, 48000],
      ]
    }
    let routeType: String
    switch first.portType {
    case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE:
      routeType = "bluetooth"
    case .headphones, .usbAudio:
      routeType = "wired_headphones"
    case .lineOut, .HDMI, .airPlay, .carAudio:
      routeType = "external_speaker"
    default:
      routeType = "mobile_speaker"
    }
    return [
      "routeType": routeType,
      "deviceName": first.portName,
      "supportedSampleRates": [44100, 48000],
    ]
  }

  private func registerNotifications() {
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleRouteChange(_:)),
      name: AVAudioSession.routeChangeNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleInterruption(_:)),
      name: AVAudioSession.interruptionNotification,
      object: nil
    )
  }

  @objc private func handleRouteChange(_ note: Notification) {
    if let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
       let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
       reason == .oldDeviceUnavailable {
      isPlayingFlag = false
    }
    DispatchQueue.main.async {
      self.channel?.invokeMethod("onNativeEvent", arguments: [
        "event": "route_changed",
        "data": self.currentRouteInfo(),
      ])
    }
  }

  @objc private func handleInterruption(_ note: Notification) {
    guard let info = note.userInfo,
          let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
          let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
    if type == .began {
      isPlayingFlag = false
    } else if type == .ended,
              let optRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt,
              AVAudioSession.InterruptionOptions(rawValue: optRaw).contains(.shouldResume) {
      try? AVAudioSession.sharedInstance().setActive(true)
      isPlayingFlag = true
    }
  }
}
