import Foundation
import Darwin

/// High-speed memory-mapped Single-Producer / Single-Consumer ring buffer stored inside
/// the shared App Group container (`group.com.cevirmen.shared`).
/// Streams 16 kHz mono Int16 PCM audio from ReplayKit Broadcast Extension to the main app
/// with sub-millisecond latency and a fixed ~512 KB memory footprint.
public final class SharedAudioRingBuffer: @unchecked Sendable {
    private struct Header {
        var magic: UInt64
        var writeCursor: UInt64
        var readCursor: UInt64
        var sampleRate: UInt32
        var channels: UInt32
    }

    private static let magicValue: UInt64 = 0x4345_5652_4D4E_3031 // "CEVRMN01"
    private static let headerSize = MemoryLayout<Header>.stride
    public static let defaultCapacity = 512 * 1024 // 512 KB (~16.3s of 16kHz Int16 mono PCM)

    private let capacity: Int
    private let totalFileSize: Int
    private var fileDescriptor: Int32 = -1
    private var mappedPointer: UnsafeMutableRawPointer?
    private let processLock = NSLock()

    public init?(fileURL: URL? = AppGroupConfig.audioRingBufferURL, capacity: Int = SharedAudioRingBuffer.defaultCapacity) {
        guard let url = fileURL else { return nil }
        self.capacity = capacity
        self.totalFileSize = Self.headerSize + capacity

        let parent = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

        let fd = open(url.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR | S_IRGRP | S_IWGRP)
        guard fd >= 0 else { return nil }
        self.fileDescriptor = fd

        var statBuf = stat()
        if fstat(fd, &statBuf) != 0 || Int(statBuf.st_size) < totalFileSize {
            guard ftruncate(fd, off_t(totalFileSize)) == 0 else {
                close(fd)
                self.fileDescriptor = -1
                return nil
            }
        }

        let ptr = mmap(nil, totalFileSize, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0)
        guard ptr != MAP_FAILED, let validPtr = ptr else {
            close(fd)
            self.fileDescriptor = -1
            return nil
        }
        self.mappedPointer = validPtr

        withCrossProcessLock {
            let header = validPtr.assumingMemoryBound(to: Header.self)
            if header.pointee.magic != Self.magicValue {
                header.pointee = Header(
                    magic: Self.magicValue,
                    writeCursor: 0,
                    readCursor: 0,
                    sampleRate: UInt32(AppGroupConfig.targetSampleRate),
                    channels: AppGroupConfig.targetChannels
                )
            }
        }
    }

    deinit {
        if let ptr = mappedPointer {
            munmap(ptr, totalFileSize)
            mappedPointer = nil
        }
        if fileDescriptor >= 0 {
            close(fileDescriptor)
            fileDescriptor = -1
        }
    }

    /// Resets both cursors (typically invoked when a new broadcast starts).
    public func reset(sampleRate: UInt32 = UInt32(AppGroupConfig.targetSampleRate), channels: UInt32 = AppGroupConfig.targetChannels) {
        guard let ptr = mappedPointer else { return }
        withCrossProcessLock {
            let header = ptr.assumingMemoryBound(to: Header.self)
            header.pointee.magic = Self.magicValue
            header.pointee.writeCursor = 0
            header.pointee.readCursor = 0
            header.pointee.sampleRate = sampleRate
            header.pointee.channels = channels
        }
    }

    /// Appends raw Int16 PCM bytes. Drops oldest unread bytes if consumer lags behind capacity.
    @discardableResult
    public func write(_ data: Data) -> Int {
        guard !data.isEmpty, let ptr = mappedPointer else { return 0 }
        return data.withUnsafeBytes { rawBuffer in
            guard let src = rawBuffer.baseAddress else { return 0 }
            return writeBytes(src, count: rawBuffer.count, basePtr: ptr)
        }
    }

    /// Appends raw PCM bytes from an unsafe pointer without allocating intermediate Data.
    @discardableResult
    public func write(bytes: UnsafeRawPointer, count: Int) -> Int {
        guard count > 0, let ptr = mappedPointer else { return 0 }
        return writeBytes(bytes, count: count, basePtr: ptr)
    }

    private func writeBytes(_ src: UnsafeRawPointer, count: Int, basePtr: UnsafeMutableRawPointer) -> Int {
        let bytesToWrite = min(count, capacity)
        let sourceOffset = count - bytesToWrite
        let ringBase = basePtr.advanced(by: Self.headerSize)

        withCrossProcessLock {
            let header = basePtr.assumingMemoryBound(to: Header.self)
            let writePos = header.pointee.writeCursor
            let readPos = header.pointee.readCursor

            // Ensure unread span never exceeds ring capacity (keep freshest live audio).
            if writePos >= readPos {
                let unread = Int(writePos - readPos)
                if unread + bytesToWrite > capacity {
                    header.pointee.readCursor = writePos + UInt64(bytesToWrite) - UInt64(capacity)
                }
            } else {
                header.pointee.readCursor = writePos
            }

            let startIndex = Int(writePos % UInt64(capacity))
            let firstChunk = min(bytesToWrite, capacity - startIndex)
            memcpy(ringBase.advanced(by: startIndex), src.advanced(by: sourceOffset), firstChunk)

            let secondChunk = bytesToWrite - firstChunk
            if secondChunk > 0 {
                memcpy(ringBase, src.advanced(by: sourceOffset + firstChunk), secondChunk)
            }

            header.pointee.writeCursor = writePos + UInt64(bytesToWrite)
        }
        return bytesToWrite
    }

    /// Reads up to `maxBytes` of unread Int16 PCM data.
    public func read(maxBytes: Int = 64 * 1024) -> Data {
        guard maxBytes > 0, let ptr = mappedPointer else { return Data() }
        let ringBase = ptr.advanced(by: Self.headerSize)
        var result = Data()

        withCrossProcessLock {
            let header = ptr.assumingMemoryBound(to: Header.self)
            let writePos = header.pointee.writeCursor
            let readPos = header.pointee.readCursor
            guard writePos > readPos else { return }

            let available = Int(min(writePos - readPos, UInt64(capacity)))
            let effectiveReadPos = writePos - UInt64(available)
            let bytesToRead = min(available, maxBytes)
            guard bytesToRead > 0 else { return }

            result = Data(count: bytesToRead)
            result.withUnsafeMutableBytes { dstBuffer in
                guard let dst = dstBuffer.baseAddress else { return }
                let startIndex = Int(effectiveReadPos % UInt64(capacity))
                let firstChunk = min(bytesToRead, capacity - startIndex)
                memcpy(dst, ringBase.advanced(by: startIndex), firstChunk)

                let secondChunk = bytesToRead - firstChunk
                if secondChunk > 0 {
                    memcpy(dst.advanced(by: firstChunk), ringBase, secondChunk)
                }
            }

            header.pointee.readCursor = effectiveReadPos + UInt64(bytesToRead)
        }
        return result
    }

    public var availableBytes: Int {
        guard let ptr = mappedPointer else { return 0 }
        var count = 0
        withCrossProcessLock {
            let header = ptr.assumingMemoryBound(to: Header.self)
            if header.pointee.writeCursor > header.pointee.readCursor {
                count = Int(min(header.pointee.writeCursor - header.pointee.readCursor, UInt64(capacity)))
            }
        }
        return count
    }

    private func withCrossProcessLock(_ body: () -> Void) {
        processLock.lock()
        defer { processLock.unlock() }
        if fileDescriptor >= 0 {
            flock(fileDescriptor, LOCK_EX)
            defer { flock(fileDescriptor, LOCK_UN) }
            body()
        }
    }
}
