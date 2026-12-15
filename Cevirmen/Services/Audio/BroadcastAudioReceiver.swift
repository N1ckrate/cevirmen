import Foundation

/// Receives real-time 16 kHz mono Int16 PCM chunks from `CevirmenBroadcastExtension`
/// via the shared App Group memory-mapped ring buffer and Darwin IPC notifications.
final class BroadcastAudioReceiver {
    var onBroadcastStarted: (() -> Void)?
    var onBroadcastStopped: (() -> Void)?
    var onPCMData: ((Data, Float) -> Void)?

    private let queue = DispatchQueue(label: "com.cevirmen.broadcast.receiver", qos: .userInteractive)
    private var ringBuffer: SharedAudioRingBuffer?
    private var pollingTimer: DispatchSourceTimer?

    private var startedToken: UUID?
    private var stoppedToken: UUID?
    private var audioToken: UUID?
    private var isMonitoring = false

    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        ringBuffer = SharedAudioRingBuffer()

        startedToken = DarwinNotificationCenter.shared.addObserver(for: AppGroupConfig.Notifications.broadcastStarted) { [weak self] in
            self?.queue.async {
                self?.startDrainTimer()
                DispatchQueue.main.async {
                    self?.onBroadcastStarted?()
                }
            }
        }

        stoppedToken = DarwinNotificationCenter.shared.addObserver(for: AppGroupConfig.Notifications.broadcastStopped) { [weak self] in
            self?.queue.async {
                self?.drainRingBuffer()
                self?.stopDrainTimer()
                DispatchQueue.main.async {
                    self?.onBroadcastStopped?()
                }
            }
        }

        audioToken = DarwinNotificationCenter.shared.addObserver(for: AppGroupConfig.Notifications.audioDataAvailable) { [weak self] in
            self?.queue.async {
                self?.drainRingBuffer()
            }
        }

        // Check if broadcast was already started before the app came to foreground
        if AppGroupConfig.sharedDefaults?.bool(forKey: AppGroupConfig.DefaultsKeys.isBroadcastActive) == true {
            let lastBeat = AppGroupConfig.sharedDefaults?.double(forKey: AppGroupConfig.DefaultsKeys.broadcastLastHeartbeat) ?? 0
            if Date().timeIntervalSince1970 - lastBeat < 5.0 {
                queue.async { [weak self] in
                    self?.startDrainTimer()
                    DispatchQueue.main.async {
                        self?.onBroadcastStarted?()
                    }
                }
            } else {
                AppGroupConfig.sharedDefaults?.set(false, forKey: AppGroupConfig.DefaultsKeys.isBroadcastActive)
            }
        }
    }

    func stopMonitoring() {
        guard isMonitoring else { return }
        isMonitoring = false

        if let token = startedToken {
            DarwinNotificationCenter.shared.removeObserver(name: AppGroupConfig.Notifications.broadcastStarted, token: token)
        }
        if let token = stoppedToken {
            DarwinNotificationCenter.shared.removeObserver(name: AppGroupConfig.Notifications.broadcastStopped, token: token)
        }
        if let token = audioToken {
            DarwinNotificationCenter.shared.removeObserver(name: AppGroupConfig.Notifications.audioDataAvailable, token: token)
        }
        startedToken = nil
        stoppedToken = nil
        audioToken = nil

        queue.async { [weak self] in
            self?.stopDrainTimer()
        }
    }

    func requestStopBroadcast() {
        AppGroupConfig.sharedDefaults?.set(true, forKey: AppGroupConfig.DefaultsKeys.broadcastStopRequested)
        AppGroupConfig.sharedDefaults?.synchronize()
        DarwinNotificationCenter.shared.post(AppGroupConfig.Notifications.requestStopBroadcast)
    }

    private func startDrainTimer() {
        guard pollingTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(45))
        timer.setEventHandler { [weak self] in
            self?.drainRingBuffer()
        }
        timer.resume()
        pollingTimer = timer
    }

    private func stopDrainTimer() {
        pollingTimer?.cancel()
        pollingTimer = nil
    }

    private func drainRingBuffer() {
        if ringBuffer == nil {
            ringBuffer = SharedAudioRingBuffer()
        }
        guard let ringBuffer else { return }
        let data = ringBuffer.read(maxBytes: 32_768)
        guard !data.isEmpty else { return }
        let rms = PCMWavEncoder.computeNormalizedRMS(pcm16Data: data)
        onPCMData?(data, rms)
    }

    deinit {
        stopMonitoring()
    }
}
