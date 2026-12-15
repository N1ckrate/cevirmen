import Foundation

public enum AppGroupConfig {
    public static let appGroupIdentifier = "group.com.cevirmen.shared"
    public static let mainAppBundleID = "com.cevirmen.app"
    public static let broadcastExtensionBundleID = "com.cevirmen.app.BroadcastExtension"
    public static let liveActivityExtensionBundleID = "com.cevirmen.app.LiveActivityExtension"
    public static let urlScheme = "cevirmen"

    public static let audioRingBufferFileName = "cevirmen_audio_ring.bin"
    public static let targetSampleRate: Double = 16_000.0
    public static let targetChannels: UInt32 = 1

    public enum Notifications {
        public static let broadcastStarted = "com.cevirmen.ipc.broadcastStarted"
        public static let broadcastStopped = "com.cevirmen.ipc.broadcastStopped"
        public static let audioDataAvailable = "com.cevirmen.ipc.audioDataAvailable"
        public static let requestStopBroadcast = "com.cevirmen.ipc.requestStopBroadcast"
        public static let stopAllTranslation = "com.cevirmen.ipc.stopAllTranslation"
    }

    public enum DefaultsKeys {
        public static let isBroadcastActive = "cevirmen.broadcast.isActive"
        public static let broadcastStartTimestamp = "cevirmen.broadcast.startTimestamp"
        public static let broadcastLastHeartbeat = "cevirmen.broadcast.lastHeartbeat"
        public static let broadcastStopRequested = "cevirmen.broadcast.stopRequested"
        public static let includeMicrophoneInBroadcast = "cevirmen.broadcast.includeMic"
    }

    public static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: appGroupIdentifier)
    }

    public static var sharedContainerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
    }

    public static var audioRingBufferURL: URL? {
        sharedContainerURL?.appendingPathComponent(audioRingBufferFileName)
    }
}
