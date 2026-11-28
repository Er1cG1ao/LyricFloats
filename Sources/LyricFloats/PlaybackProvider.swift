import AppKit
import Darwin
import Foundation
import LyricFloatsCore

struct PlayerReading: Codable, Sendable {
    let running: Bool
    let state: PlaybackState
    var track: TrackMetadata? = nil
    var position: TimeInterval? = nil
    var appleEventError: Int? = nil
}

protocol ProbePlaybackProvider: Sendable {
    func read() async throws -> PlayerReading
}

final class MusicPlaybackProvider: ProbePlaybackProvider, @unchecked Sendable {
    private let worker = DispatchQueue(label: "LyricFloats.playback", qos: .utility)
    // The worker alone owns the subprocess and its pipes.
    private var connection: Connection?

    func read() async throws -> PlayerReading {
        try await withCheckedThrowingContinuation { continuation in
            worker.async {
                do {
                    if self.connection?.process.isRunning != true {
                        self.connection = try Connection()
                    }
                    guard let connection = self.connection else { throw HelperFailure.disconnected }
                    continuation.resume(returning: try connection.read())
                } catch {
                    self.connection = nil
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private enum HelperFailure: Error {
        case disconnected, malformedResponse, timedOut
    }

    private final class Connection {
        let process = Process()
        let input = Pipe()
        let output = Pipe()

        init() throws {
            guard let executable = Bundle.main.executableURL else { throw HelperFailure.disconnected }
            process.executableURL = executable
            process.arguments = ["--playback-helper"]
            process.standardInput = input
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
        }

        deinit {
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
        }

        func read() throws -> PlayerReading {
            try input.fileHandleForWriting.write(contentsOf: Data([10]))
            var response = Data()
            let deadline = ContinuousClock.now.advanced(by: .seconds(60))
            let descriptor = output.fileHandleForReading.fileDescriptor
            var readiness = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            var buffer = [UInt8](repeating: 0, count: 4096)
            while response.count < 65_536 {
                let remaining = ContinuousClock.now.duration(to: deadline).secondsDouble
                guard remaining > 0 else { throw HelperFailure.timedOut }
                let ready = poll(&readiness, 1, Int32((remaining * 1000).rounded(.up)))
                if ready < 0, errno == EINTR { continue }
                guard ready != 0 else { throw HelperFailure.timedOut }
                guard ready > 0 else { throw HelperFailure.disconnected }
                let bytes = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
                if bytes < 0, errno == EINTR { continue }
                guard bytes > 0 else { throw HelperFailure.disconnected }
                let data = Data(buffer.prefix(bytes))
                if let end = data.firstIndex(of: 10) {
                    response.append(contentsOf: data[..<end])
                    return try JSONDecoder().decode(PlayerReading.self, from: response)
                }
                response.append(data)
            }
            throw HelperFailure.malformedResponse
        }
    }
}

struct DemoPlaybackProvider: ProbePlaybackProvider {
    static let track = TrackMetadata(id: "demo", title: "Light on the Landing", artist: "LyricFloats",
                                     album: "Synthetic fixture", duration: 26)
    let start = ContinuousClock.now

    func read() async throws -> PlayerReading {
        let position = start.duration(to: .now).secondsDouble.truncatingRemainder(dividingBy: Self.track.duration)
        return PlayerReading(running: false, state: .playing, track: Self.track, position: position)
    }
}

@MainActor
enum PlaybackHelper {
    static let bundleID = "com.apple.Music"

    static func run() {
        let script = NSAppleScript(source: """
            with timeout of 3 seconds
                tell application id "com.apple.Music"
                    set probeTransport to player state
                    if probeTransport is stopped then return {"stopped"}
                    if probeTransport is paused then
                        set probeStateName to "paused"
                    else if probeTransport is playing then
                        set probeStateName to "playing"
                    else
                        return {"unavailable"}
                    end if
                    set probePosition to player position
                    set probeTrack to current track
                    set probeTrackID to ""
                    try
                        set probeTrackID to persistent ID of probeTrack
                    end try
                    return {probeStateName, probePosition, name of probeTrack, artist of probeTrack, album of probeTrack, duration of probeTrack, probeTrackID}
                end tell
            end timeout
            """)
        let encoder = JSONEncoder()
        while readLine() != nil {
            autoreleasepool {
                let sample = readMusic(script)
                if let payload = try? encoder.encode(sample) {
                    try? FileHandle.standardOutput.write(contentsOf: payload + Data([10]))
                }
            }
        }
    }

    private static func readMusic(_ script: NSAppleScript?) -> PlayerReading {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            return PlayerReading(running: false, state: .unavailable)
        }
        guard let script else { return PlayerReading(running: true, state: .unavailable) }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            return PlayerReading(running: true, state: .unavailable,
                                 appleEventError: (error[NSAppleScript.errorNumber] as? NSNumber)?.intValue)
        }
        let stateName = result.atIndex(1)?.stringValue
        let state = stateName.flatMap(PlaybackState.init(rawValue:)) ?? .unavailable
        guard state == .playing || state == .paused,
              let title = result.atIndex(3)?.stringValue, let artist = result.atIndex(4)?.stringValue,
              let position = result.atIndex(2)?.coerce(toDescriptorType: 0x646F7562)?.doubleValue,
              let duration = result.atIndex(6)?.coerce(toDescriptorType: 0x646F7562)?.doubleValue,
              position.isFinite, position >= 0, duration.isFinite, duration >= 0 else {
            return PlayerReading(running: true, state: state)
        }
        let persistentID = result.atIndex(7)?.stringValue
        let album = result.atIndex(5)?.stringValue
        let track = TrackMetadata(id: persistentID?.isEmpty == false ? persistentID : nil,
                                  title: title, artist: artist, album: album, duration: duration)
        return PlayerReading(running: true, state: state, track: track, position: position)
    }
}
