import Foundation
import SwiftUI
import WebKit

/// Controller for communicating bidirectionally with the embedded `WKWebView` HTML5 `<video>` bridge.
@MainActor
final class EmbeddedWebVideoController: ObservableObject {
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var isPaused: Bool = true
    @Published var playbackRate: Double = 1.0
    @Published var pageTitle: String = ""
    @Published var isLoading: Bool = false
    @Published var corsBlockedDetected: Bool = false
    @Published var captionSourceStatus: String = "Altyazı izi aranıyor..."

    var onExtractedCaptions: (([TimedCaptionCue]) -> Void)?
    var onLiveTextCue: ((String, TimeInterval) -> Void)?
    var onWebAudioPCM16: ((Data, Float, TimeInterval) -> Void)?

    weak var webView: WKWebView?

    func load(urlString: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed) else { return }
        corsBlockedDetected = false
        captionSourceStatus = "Sayfa yükleniyor..."
        currentTime = 0
        duration = 0
        var request = URLRequest(url: url)
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )
        webView?.load(request)
    }

    func seek(to seconds: TimeInterval) {
        let clamped = max(0, seconds)
        webView?.evaluateJavaScript("window.__cevirmen && window.__cevirmen.seek(\(clamped));", completionHandler: nil)
    }

    func skip(by delta: TimeInterval) {
        webView?.evaluateJavaScript("window.__cevirmen && window.__cevirmen.skip(\(delta));", completionHandler: nil)
    }

    func setPlaybackRate(_ rate: Double) {
        playbackRate = rate
        webView?.evaluateJavaScript("window.__cevirmen && window.__cevirmen.setRate(\(rate));", completionHandler: nil)
    }

    func togglePlayPause() {
        webView?.evaluateJavaScript("window.__cevirmen && window.__cevirmen.togglePlay();", completionHandler: nil)
    }

    func triggerWebAudioCapture() {
        webView?.evaluateJavaScript("window.__cevirmen && window.__cevirmen.startAudioCapture();", completionHandler: nil)
    }
}

/// Inline `WKWebView` video player (`allowsInlineMediaPlayback = true`) with injected JS bridge:
/// 1. Syncs HTML5 `<video>` `currentTime`, duration, and controls
/// 2. Automatically extracts YouTube timed-text / WebVTT caption tracks for instant zero-lag translation
/// 3. Captures Web Audio PCM chunks (`AudioContext`) when no caption track exists, detecting strict CORS blocks.
struct EmbeddedWebVideoView: UIViewRepresentable {
    @ObservedObject var controller: EmbeddedWebVideoController
    let initialURL: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let userContent = WKUserContentController()
        let script = WKUserScript(
            source: Self.bridgeJavaScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        )
        userContent.addUserScript(script)
        userContent.add(WeakScriptMessageProxy(delegate: context.coordinator), name: "cevirmenBridge")
        config.userContentController = userContent

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 1.0)
        webView.scrollView.backgroundColor = UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 1.0)
        webView.allowsBackForwardNavigationGestures = true
        controller.webView = webView

        if let initialURL, !initialURL.isEmpty {
            controller.load(urlString: initialURL)
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        controller.webView = uiView
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "cevirmenBridge")
        uiView.stopLoading()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        private let controller: EmbeddedWebVideoController

        init(controller: EmbeddedWebVideoController) {
            self.controller = controller
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            Task { @MainActor in
                controller.isLoading = true
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                controller.isLoading = false
                controller.pageTitle = webView.title ?? ""
            }
            webView.evaluateJavaScript("window.__cevirmen && window.__cevirmen.scanNow();", completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == "cevirmenBridge",
                  let dict = message.body as? [String: Any],
                  let type = dict["type"] as? String else {
                return
            }

            Task { @MainActor in
                switch type {
                case "timeUpdate":
                    controller.currentTime = (dict["currentTime"] as? Double) ?? controller.currentTime
                    controller.duration = (dict["duration"] as? Double) ?? controller.duration
                    controller.isPaused = (dict["paused"] as? Bool) ?? controller.isPaused
                    if let rate = dict["playbackRate"] as? Double {
                        controller.playbackRate = rate
                    }
                    if let title = dict["title"] as? String, !title.isEmpty {
                        controller.pageTitle = title
                    }

                case "captionsExtracted":
                    if let rawCues = dict["cues"] as? [[String: Any]] {
                        let cues: [TimedCaptionCue] = rawCues.compactMap { item in
                            guard let start = item["start"] as? Double,
                                  let dur = item["dur"] as? Double,
                                  let text = item["text"] as? String else { return nil }
                            let cleaned = text
                                .replacingOccurrences(of: "\n", with: " ")
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cleaned.isEmpty else { return nil }
                            return TimedCaptionCue(
                                startTime: start,
                                endTime: start + max(0.8, dur),
                                originalText: cleaned
                            )
                        }
                        if !cues.isEmpty {
                            controller.captionSourceStatus = "Altyazı izi bulundu (\(cues.count) satır) — Sıfır gecikme senkronu"
                            controller.onExtractedCaptions?(cues)
                        }
                    }

                case "liveCue":
                    if let text = dict["text"] as? String, !text.isEmpty {
                        let ts = (dict["time"] as? Double) ?? controller.currentTime
                        controller.captionSourceStatus = "HTML5 canlı altyazı izi algılandı"
                        controller.onLiveTextCue?(text, ts)
                    }

                case "audioPCM":
                    if let b64 = dict["data"] as? String,
                       let pcmData = Data(base64Encoded: b64) {
                        let rms = PCMWavEncoder.computeNormalizedRMS(pcm16Data: pcmData)
                        let ts = (dict["time"] as? Double) ?? controller.currentTime
                        controller.captionSourceStatus = "Web Audio canlı ses yakalama aktif"
                        controller.onWebAudioPCM16?(pcmData, rms, ts)
                    }

                case "corsBlocked":
                    controller.corsBlockedDetected = true
                    controller.captionSourceStatus = "Site ses erişimini (CORS) kısıtlıyor — Yayın Modu önerilir"

                case "status":
                    if let msg = dict["message"] as? String {
                        controller.captionSourceStatus = msg
                    }

                default:
                    break
                }
            }
        }
    }

    private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
        weak var delegate: WKScriptMessageHandler?
        init(delegate: WKScriptMessageHandler) {
            self.delegate = delegate
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            delegate?.userContentController(userContentController, didReceive: message)
        }
    }

    /// Lightweight resilient JavaScript bridge for HTML5 `<video>`, YouTube timed-text extraction,
    /// and Web Audio API 16 kHz PCM capture with strict-CORS detection.
    private static let bridgeJavaScript = #"""
    (function() {
      if (window.__cevirmenInstalled) return;
      window.__cevirmenInstalled = true;

      const post = (payload) => {
        try {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.cevirmenBridge) {
            window.webkit.messageHandlers.cevirmenBridge.postMessage(payload);
          }
        } catch (_) {}
      };

      let activeVideo = null;
      let audioCtx = null;
      let audioSource = null;
      let scriptNode = null;
      let captionsLoadedForURL = null;
      let zeroFrameStreak = 0;
      let webAudioActive = false;

      function findPrimaryVideo() {
        const videos = Array.from(document.querySelectorAll('video'));
        if (!videos.length) return null;
        return videos.find(v => !v.paused && v.readyState >= 2) || videos[0];
      }

      function attachVideoListeners(video) {
        if (!video || video.__cevirmenBound) return;
        video.__cevirmenBound = true;
        video.setAttribute('playsinline', 'true');
        video.setAttribute('webkit-playsinline', 'true');

        const sendTime = () => {
          post({
            type: 'timeUpdate',
            currentTime: Number.isFinite(video.currentTime) ? video.currentTime : 0,
            duration: Number.isFinite(video.duration) ? video.duration : 0,
            paused: !!video.paused,
            playbackRate: video.playbackRate || 1.0,
            title: document.title || ''
          });
        };

        video.addEventListener('timeupdate', sendTime);
        video.addEventListener('play', () => {
          sendTime();
          if (audioCtx && audioCtx.state === 'suspended') {
            audioCtx.resume().catch(() => {});
          }
        });
        video.addEventListener('pause', sendTime);
        video.addEventListener('ratechange', sendTime);

        // Listen to native HTML5 textTracks cues
        try {
          const tracks = video.textTracks;
          for (let i = 0; i < tracks.length; i++) {
            const tr = tracks[i];
            if (tr.kind === 'subtitles' || tr.kind === 'captions') {
              tr.mode = 'hidden';
              tr.addEventListener('cuechange', () => {
                if (tr.activeCues && tr.activeCues.length > 0) {
                  const text = Array.from(tr.activeCues).map(c => c.text || '').join(' ').trim();
                  if (text) post({ type: 'liveCue', text: text, time: video.currentTime || 0 });
                }
              });
            }
          }
        } catch (_) {}
      }

      function parseYouTubeTimedTextJSON3(json) {
        const cues = [];
        if (!json || !Array.isArray(json.events)) return cues;
        for (const ev of json.events) {
          if (!ev.segs || !ev.segs.length) continue;
          const text = ev.segs.map(s => s.utf8 || '').join('').replace(/\s+/g, ' ').trim();
          if (!text) continue;
          const start = (ev.tStartMs || 0) / 1000.0;
          const dur = (ev.dDurationMs || 2500) / 1000.0;
          cues.push({ start, dur, text });
        }
        return cues;
      }

      function parseTimedTextXML(xmlText) {
        const cues = [];
        const doc = new DOMParser().parseFromString(xmlText, 'text/xml');
        const nodes = doc.querySelectorAll('text, p');
        nodes.forEach(node => {
          const start = parseFloat(node.getAttribute('start') || (parseFloat(node.getAttribute('t') || '0') / 1000.0));
          const dur = parseFloat(node.getAttribute('dur') || (parseFloat(node.getAttribute('d') || '2500') / 1000.0));
          const text = (node.textContent || '').replace(/\s+/g, ' ').trim();
          if (text && Number.isFinite(start)) {
            cues.push({ start, dur: Number.isFinite(dur) ? dur : 2.5, text });
          }
        });
        return cues;
      }

      async function tryExtractYouTubeCaptions() {
        if (captionsLoadedForURL === location.href) return true;
        try {
          let pr = window.ytInitialPlayerResponse;
          if (!pr) {
            const scripts = Array.from(document.querySelectorAll('script'));
            for (const s of scripts) {
              const txt = s.textContent || '';
              const m = txt.match(/ytInitialPlayerResponse\s*=\s*(\{.+?\});/);
              if (m && m[1]) {
                try { pr = JSON.parse(m[1]); break; } catch (_) {}
              }
            }
          }
          const tracks = pr?.captions?.playerCaptionsTracklistRenderer?.captionTracks;
          if (!tracks || !tracks.length) return false;

          // Prefer manual track over ASR, or English/original track
          const preferred = tracks.find(t => t.kind !== 'asr') || tracks[0];
          if (!preferred || !preferred.baseUrl) return false;

          let cues = [];
          const jsonUrl = preferred.baseUrl + (preferred.baseUrl.includes('?') ? '&' : '?') + 'fmt=json3';
          const resp = await fetch(jsonUrl);
          if (resp.ok) {
            const raw = await resp.text();
            if (raw.trim().startsWith('{')) {
              cues = parseYouTubeTimedTextJSON3(JSON.parse(raw));
            } else {
              cues = parseTimedTextXML(raw);
            }
          }
          if (cues.length > 0) {
            captionsLoadedForURL = location.href;
            post({ type: 'captionsExtracted', cues: cues.slice(0, 600) });
            return true;
          }
        } catch (_) {}
        return false;
      }

      function int16ToBase64(int16Arr) {
        const bytes = new Uint8Array(int16Arr.buffer, int16Arr.byteOffset, int16Arr.byteLength);
        let binary = '';
        const chunk = 0x8000;
        for (let i = 0; i < bytes.length; i += chunk) {
          binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
        }
        return btoa(binary);
      }

      function startAudioCapture() {
        const video = findPrimaryVideo();
        if (!video || webAudioActive) return;

        try {
          const AC = window.AudioContext || window.webkitAudioContext;
          if (!AC) {
            post({ type: 'corsBlocked' });
            return;
          }
          audioCtx = new AC();
          audioSource = audioCtx.createMediaElementSource(video);
          scriptNode = audioCtx.createScriptProcessor(4096, 1, 1);

          let accum = [];
          const targetRate = 16000;
          const srcRate = audioCtx.sampleRate || 48000;
          const ratio = srcRate / targetRate;
          zeroFrameStreak = 0;

          scriptNode.onaudioprocess = (ev) => {
            if (!video || video.paused) return;
            const input = ev.inputBuffer.getChannelData(0);
            let peak = 0;
            for (let i = 0; i < input.length; i++) {
              const a = Math.abs(input[i]);
              if (a > peak) peak = a;
            }
            if (peak < 0.00001 && !video.muted && video.volume > 0.05) {
              zeroFrameStreak++;
              if (zeroFrameStreak === 25) {
                post({ type: 'corsBlocked' });
              }
              return;
            }
            zeroFrameStreak = 0;

            const outLen = Math.max(1, Math.floor(input.length / ratio));
            for (let i = 0; i < outLen; i++) {
              const idx = Math.min(input.length - 1, Math.floor(i * ratio));
              const s = Math.max(-1, Math.min(1, input[idx]));
              accum.push(Math.round(s * 32767));
            }

            if (accum.length >= 6400) {
              const int16 = new Int16Array(accum);
              accum = [];
              post({
                type: 'audioPCM',
                data: int16ToBase64(int16),
                time: video.currentTime || 0
              });
            }
          };

          audioSource.connect(scriptNode);
          scriptNode.connect(audioCtx.destination);
          webAudioActive = true;
          post({ type: 'status', message: 'Altyazı izi yok — Web Audio yakalama etkin' });
        } catch (err) {
          post({ type: 'corsBlocked' });
        }
      }

      async function scanNow() {
        const video = findPrimaryVideo();
        if (video) {
          activeVideo = video;
          attachVideoListeners(video);
          const gotCaptions = await tryExtractYouTubeCaptions();
          if (!gotCaptions && !webAudioActive) {
            startAudioCapture();
          }
        }
      }

      window.__cevirmen = {
        scanNow,
        startAudioCapture,
        seek: (sec) => {
          const v = findPrimaryVideo();
          if (v) v.currentTime = Math.max(0, sec);
        },
        skip: (delta) => {
          const v = findPrimaryVideo();
          if (v) v.currentTime = Math.max(0, (v.currentTime || 0) + delta);
        },
        setRate: (rate) => {
          const v = findPrimaryVideo();
          if (v) v.playbackRate = rate;
        },
        togglePlay: () => {
          const v = findPrimaryVideo();
          if (!v) return;
          if (v.paused) v.play().catch(() => {});
          else v.pause();
        }
      };

      setInterval(scanNow, 2500);
      setTimeout(scanNow, 800);
    })();
    """#
}
