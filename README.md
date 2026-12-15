# Çevirmen — Native iOS Real-Time Video & Livestream Subtitle Translator

**Çevirmen** is a native iOS (Swift 5.9+ / SwiftUI / iOS 17.4+) real-time video and livestream subtitle translator built with a cinema dark-mode interface (`#0B0D12`, electric teal `#2DD4BF`, warm amber `#FBBF24`) and Turkish-first defaults.

## Multi-Target Architecture (`project.yml`)
- **`Cevirmen`** (`com.cevirmen.app`): Main SwiftUI app with Live Broadcast + Ambient Mic mode, "Linkle İzle" Embedded Player (`WKWebView` JS caption/WebAudio bridge + `AVPlayer` `MTAudioProcessingTap`), native `AVPictureInPictureController` floating subtitle bar (`AVSampleBufferDisplayLayer`), Subtitle Styling Studio, SwiftData Transcript Archive + Gemini AI Summarization + `.SRT`/`.TXT` export, Tap-to-Save Vocabulary Book ("Kelime Defteri"), and Settings + Apple Offline Language Pack Manager.
- **`CevirmenBroadcastExtension`** (`com.cevirmen.app.BroadcastExtension`): Ultra-lean `RPBroadcastSampleHandler` capturing internal system audio (`RPSampleBufferType.audioApp`, handling iOS big-endian LPCM -> 16 kHz mono Int16 conversion) and streaming chunks via an `mmap` App Group ring buffer (`group.com.cevirmen.shared`) + Darwin notifications.
- **`CevirmenLiveActivityExtension`** (`com.cevirmen.app.LiveActivityExtension`): `WidgetKit` + `ActivityKit` Dynamic Island & Lock Screen Live Activity mirroring live subtitles and exposing a one-tap interactive `StopTranslationIntent` (`LiveActivityIntent`).
- **`CevirmenTests`**: Unit tests covering ring-buffer IPC wrap-around, WAV/RMS encoding, `.SRT` generation, Gemini JSON parsing, and URL classification.

## Building `Cevirmen.ipa`
- **From Windows / Linux (Automated Cloud Build):** Push to GitHub and download `Cevirmen.ipa` from the **Build Cevirmen IPA** GitHub Actions workflow (`.github/workflows/build_ipa.yml`). See [`IPA_NASIL_ALINIR.txt`](IPA_NASIL_ALINIR.txt) for step-by-step Turkish instructions.
- **On macOS with Xcode 16+:**
  ```bash
  brew install xcodegen
  xcodegen generate
  xcodebuild -project Cevirmen.xcodeproj -scheme Cevirmen -configuration Release -sdk iphoneos CODE_SIGNING_ALLOWED=NO build
  ```
