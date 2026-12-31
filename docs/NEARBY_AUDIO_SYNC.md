# DesiBeats — Local Multi-Device Nearby Audio Sync Documentation

## 1. Overview
DesiBeats provides a **zero-internet, local Wi-Fi / Hotspot / Wi-Fi Direct multi-device audio sharing system** (`Nearby Music Party`). One phone acts as the **Host** (master playback controller & real-time audio broadcaster), while one or more nearby phones act as **Receivers** playing synchronized stereo audio through their own speakers with independent local volume and optional Left/Right channel separation.

---

## 2. Connectivity & Discovery Layers

Handled natively in [`MultiDeviceSyncManager.kt`](../android/app/src/main/kotlin/com/velour/music/velour_music/MultiDeviceSyncManager.kt):

1. **UDP LAN / Hotspot Broadcast Beacon (Port `45891`):**
   - Host periodically broadcasts a JSON `DBSYNC_BEACON` payload (`magic`, `sessionId`, `deviceName`, `port`) on `255.255.255.255` and active interface broadcast addresses.
   - Receiver listens on `45891` and lists discovered hosts (`lan:<ip>`).
2. **Hotspot Gateway Active Probe (`HOST_PROBE`):**
   - Receiver resolves candidate gateway IPs from `ConnectivityManager` (`TRANSPORT_WIFI`), `WifiManager.dhcpInfo.gateway`, and `wlan*` interfaces, then probes TCP port `45890` (`HOST_PROBE` -> `HOST_PROBE_ACK`) so Mobile Hotspot sync works without router multicast.
   - Outgoing TCP sockets bind to `findWifiNetwork()` (`TRANSPORT_WIFI`) when present so cellular mobile data does not intercept LAN/Hotspot routes.
3. **In-App Local-Only Hotspot (`startLocalOnlyHotspot`):**
   - Uses Android `WifiManager.LocalOnlyHotspotCallback` (`Android O+`) when Location + Wi-Fi permissions are enabled, publishing temporary SSID/passphrase/IP to the UI.
4. **Wi-Fi Direct (`WifiP2pManager` + DNS-SD):**
   - Registers local Bonjour/DNS-SD service `DesiBeatsSync` (`_desibeats_sync._tcp`) including session metadata and Android `Q+` P2P group credentials (`ssid` / `psk`) for silent group connection.

---

## 3. Transport Protocols & Packet Format

### A. Reliable Control & Clock Sync — TCP (`Port 45890`, `tcpNoDelay = true`)
- **Handshake:** `JOIN_REQUEST` (`requestId`, `deviceId`, `deviceName`, `udpPort`, `pinHash`, `qrToken`) -> `JOIN_RESPONSE` (`accepted`, `sessionId`, `hostName`, `generation`).
- **Playback State & Commands:** `PLAY`, `PAUSE`, `RESUME`, `NEXT`, `PREVIOUS`, `SEEK`, `SET_SPEED`, `TRACK_INFO`, `SYNC_SNAPSHOT` (includes `generation`, `positionMs`, `durationMs`, `hostTimestampUs`, `scheduledAtHostUs`, `playbackSpeed`).
- **Party Control Relays:** `PARTY_*` and `HOST_TRANSFER` messages (collaborative queue requests, votes, DJ permissions, reactions, speaker L/R assignments).
- **Clock & Quality Telemetry:** `CLOCK_PING` -> `CLOCK_PONG` measures RTT (`bestRttUs`), EMA-smoothed `clockOffsetUs`, packet loss %, jitter buffer occupancy (ms), and drift (ms).

### B. Low-Latency Audio Streaming — UDP (`Port 45892`)
Implemented in [`AudioSyncPacketCodec`](../android/app/src/main/kotlin/com/velour/music/velour_music/ImaAdpcmCodec.kt):
- **Compression:** Stereo 4-bit **IMA-ADPCM** (`1 byte/stereo frame` -> ~4:1 reduction vs PCM16).
- **48-Byte Big-Endian Header (`DBSY`):**
  - `magic` (`0x44425359` / `"DBSY"`, 4 B)
  - `sessionHash` (`sessionId.hashCode()`, 4 B)
  - `sequence` (uint32, 4 B), `generation` (int32, 4 B)
  - `positionMs` (int64, 8 B), `hostTimestampUs` (int64, 8 B)
  - `sampleRate` (int32, 4 B), `channels` (`2`, 1 B), `flags` (`0x01` ADPCM, 1 B), `frameCount` (uint16, 2 B)
  - Per-packet initial ADPCM state (`predL`, `idxL`, `pad`, `predR`, `idxR`, `pad` — 8 B) so any lost datagram remains isolated and never corrupts subsequent packets.
- **Host Batching:** `startHostAudioBroadcaster` reads `hostTapRing_` into `480..640` frame batches (~`10–13.3 ms` @ `48 kHz`) using a reusable `DatagramPacket`.
- **Receiver UDP Socket:** Binds wildcard `0.0.0.0:45892` with `receiveBufferSize = 256 KB` so packets work across both Wi-Fi/Hotspot (`wlan0`) and Wi-Fi Direct (`p2p0`).

---

## 4. End-to-End Audio & Synchronization Pipeline

```text
Host MediaCodec -> ringBuffer_ -> AAudio onAudioCallback (48kHz float32)
   |
   +--> hostTapRing_ (pre-DSP dry tap) -> readHostTapPcm16 -> IMA-ADPCM UDP (45892)
   |                                                               |
   +--> hostDelayBuf_ (60ms speaker alignment while >=1 recv)      v
   |                                                   Receiver RecvUdp (0.0.0.0:45892)
   v                                                               |
Host Speaker (DSP -> AAudio)                                       v
                                                       AudioJitterBuffer (TreeMap + forward PLC)
                                                                   | (prefill >= 46ms)
                                                                   v
                                                       pushReceiverPcm16 -> ringBuffer_ (~55ms target)
                                                                   | (40..72ms 1.0x deadband, smooth drift)
                                                                   v
                                                       Receiver AAudio Callback (DSP + Local Vol + L/R)
```

Key C++ real-time details in [`android_audio_pipeline.cpp`](../native/dsp/src/android_audio_pipeline.cpp):
- **Receiver Mode Guard:** `decoderLoop()` skips `ringBuffer_.clear()` while `receiverMode_ == true`, closing only idle local codecs with `releaseSource(false)` so active network audio is never wiped.
- **Phase-Continuous Drift Correction:** Deadband `40..72 ms` runs bit-exact `1.0x`; outside deadband, gentle fractional linear resampling (`0.993x .. 1.010x`) regulates occupancy around `~55 ms` while preserving `rateWorkBuf_` carry frames on underruns.
- **Smooth Underrun Edge Ramp:** If a severe Wi-Fi stall empties `ringBuffer_`, a `32`-frame (`~0.67 ms`) ramp-out / ramp-in avoids step-function pops.
- **Host Speaker Alignment (`hostDelayBuf_`):** When `>= 1` accepted Receiver is connected, Host crossfades (`~45 ms` ramp) its local speaker output to a `60 ms` circular delay line after tapping `hostTapRing_` at `0 ms`, keeping Host and Receiver speakers aligned without audible echo.

---

## 5. Required Android Permissions & Power Management

Declared in [`AndroidManifest.xml`](../android/app/src/main/AndroidManifest.xml):
- `INTERNET`, `ACCESS_WIFI_STATE`, `CHANGE_WIFI_STATE`, `ACCESS_NETWORK_STATE`
- `NEARBY_WIFI_DEVICES` (`Android 13+`, `neverForLocation`) / `ACCESS_FINE_LOCATION` & `ACCESS_COARSE_LOCATION` (`Android <= 12`)
- `WAKE_LOCK` (`WifiManager.WIFI_MODE_FULL_LOW_LATENCY` + `PowerManager.PARTIAL_WAKE_LOCK` while session is active, released on `stopAllSessions`).

---

## 6. Project File Reference

| Layer | File | Responsibility |
|---|---|---|
| Native Audio | [`native/dsp/src/android_audio_pipeline.cpp`](../native/dsp/src/android_audio_pipeline.cpp) | C++ `AAudio`/`OpenSL ES` pipeline, `hostTapRing_`, `hostDelayBuf_`, `ringBuffer_`, continuous resampler, Stage-3 diag ring |
| Native Ring | [`native/dsp/include/lock_free_ring_buffer.h`](../native/dsp/include/lock_free_ring_buffer.h) | Wait-free SPSC `LockFreePcmRingBuffer` |
| JNI Bridge | [`NativeAudioEngine.kt`](../android/app/src/main/kotlin/com/velour/music/velour_music/NativeAudioEngine.kt) | Audio focus, device routing callbacks, JNI bindings for tap, receiver mode, host delay, L/R channel, telemetry |
| Sync Engine | [`MultiDeviceSyncManager.kt`](../android/app/src/main/kotlin/com/velour/music/velour_music/MultiDeviceSyncManager.kt) | Wi-Fi Direct, Hotspot probe, Beacon, TCP server/client, UDP host/receiver threads, clock sync & drift regulation |
| Codec | [`ImaAdpcmCodec.kt`](../android/app/src/main/kotlin/com/velour/music/velour_music/ImaAdpcmCodec.kt) | `AudioSyncPacketCodec` (48-byte `DBSY` framing + stereo 4-bit IMA-ADPCM encode/decode) |
| Jitter Buffer | [`AudioJitterBuffer.kt`](../android/app/src/main/kotlin/com/velour/music/velour_music/AudioJitterBuffer.kt) | Sequence-ordered `TreeMap` queue, gap waiting, forward cosine-bridged PLC |
| Diagnostics | [`SyncPcmDiagnostics.kt`](../android/app/src/main/kotlin/com/velour/music/velour_music/SyncPcmDiagnostics.kt) | 3-point synchronized WAV capture (`Stage 1` Host pre-ADPCM, `Stage 2` Recv post-ADPCM, `Stage 3` Recv pre-AAudio) |
| Platform Channel | [`MainActivity.kt`](../android/app/src/main/kotlin/com/velour/music/velour_music/MainActivity.kt) | Exposes `com.velour.music/audio_sync` `MethodChannel` to Dart |
| Dart Service | [`lib/data/services/audio_sync_service.dart`](../lib/data/services/audio_sync_service.dart) | `AudioSyncTransport` interface & `MethodChannelAudioSyncTransport` |
| State Provider | [`lib/state/audio_sync_provider.dart`](../lib/state/audio_sync_provider.dart) | Host/Receiver lifecycle, auto-reconnect, host playback observer wiring |
| Party Managers | [`lib/state/sync/party_security_manager.dart`](../lib/state/sync/party_security_manager.dart), [`collaborative_queue_manager.dart`](../lib/state/sync/collaborative_queue_manager.dart), [`party_participant_manager.dart`](../lib/state/sync/party_participant_manager.dart), [`connection_quality_monitor.dart`](../lib/state/sync/connection_quality_monitor.dart) | SHA-256 PIN/QR tokens, voted queue, DJ role permissions, participant latency/loss grading |
| Models | [`lib/domain/entities/audio_sync_models.dart`](../lib/domain/entities/audio_sync_models.dart), [`party_sync_models.dart`](../lib/domain/entities/party_sync_models.dart) | Typed sync commands, diagnostics, QR/security, party queue models |
| UI Screen | [`lib/features/sync/nearby_party_screen.dart`](../lib/features/sync/nearby_party_screen.dart) | `Session & QR`, `Queue & Vote`, `Group & DJ`, `Audio & Vibe` + 3-point PCM diagnostic panel |
| Unit Tests | [`test/audio_sync_test.dart`](../test/audio_sync_test.dart) | Sync state, permissions, PIN/QR, queue voting, DJ mode, L/R speaker & host transfer tests |

---

## 7. Diagnostics Verification (`Capture 8s PCM`)

Verified on physical Android devices (`ZD222CMWMS` Receiver @ `48000 Hz`):
- **Before `decoderLoop()` receiver-guard fix:** `RecvRing = 0..34 ms`, `recvUnderruns = 112`, `stage3ZeroDrops = 41` (`53.8%` silence in `978 ms`).
- **After fix:** `RecvRing = 32..100 ms`, `recvUnderruns = 0`, `xruns = 0`, `udpPacketsReceived = 236` (`0` gaps, `0` OOO, `0` PLC), `stage2ZeroDrops = 0`, `stage3ZeroDrops = 0` (`181,464` aligned frames matched with `maxAbsDiff = 1` LSB, `meanAbsDiff = 0.010` over `3.78 s`).
- **Note on USB Screen Mirroring (`scrcpy`):** Running `scrcpy` with default audio forwarding redirects `STREAM_MUSIC` / `USAGE_MEDIA` to `AUDIO_DEVICE_OUT_REMOTE_SUBMIX` and mutes the physical speaker; use `scrcpy --no-audio` or `--audio-dup` when testing speaker output over USB.
