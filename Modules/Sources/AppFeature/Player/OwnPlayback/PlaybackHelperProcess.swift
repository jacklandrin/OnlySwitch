import AppKit
import Darwin
import Extensions
import Foundation
import OSLog

/// The host side of the helper pipe. The live implementation spawns the helper child process.
@MainActor
protocol PlaybackHelperTransport: AnyObject {
    var identity: OwnPlaybackSource.HelperIdentity? { get }
    /// Returns true when the helper is running (already or newly started).
    func start(onEvent: @escaping @MainActor (PlaybackHelperEvent) -> Void,
               onTerminate: @escaping @MainActor () -> Void) -> Bool
    func send(_ command: PlaybackHelperCommand)
    func terminate()
}

/// Spawns the playback helper (this executable with `--onlyswitch-audio-helper`) and speaks the line
/// protocol over its pipes. Playback lives in the child so the Sound Mixer can tap it without capturing
/// the main app's processed replay.
@MainActor
final class PlaybackHelperProcess: PlaybackHelperTransport {
    nonisolated static let helperArgument = "--onlyswitch-audio-helper"

    private var process: Process?
    private var commandInput: PlaybackHelperCommandWriter?
    private var generation: UUID?

    var identity: OwnPlaybackSource.HelperIdentity? {
        guard let process, process.isRunning, let generation else { return nil }
        return .init(pid: process.processIdentifier, generation: generation)
    }

    func start(onEvent: @escaping @MainActor (PlaybackHelperEvent) -> Void,
               onTerminate: @escaping @MainActor () -> Void) -> Bool {
        if process?.isRunning == true { return true }
        guard let executable = Bundle.main.executableURL else { return false }
        let child = Process()
        let input = Pipe()
        let output = Pipe()
        child.executableURL = executable
        child.arguments = [Self.helperArgument]
        child.environment = ProcessInfo.processInfo.environment.filter { key, _ in
            !key.hasPrefix("XCTest") && !key.hasPrefix("XCInject") && key != "DYLD_INSERT_LIBRARIES"
        }
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        let generation = UUID()
        child.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == generation else { return }
                self.commandInput?.close()
                self.commandInput = nil
                self.process = nil
                self.generation = nil
                onTerminate()
            }
        }
        do { try child.run() } catch {
            Logger.player.error("Playback helper failed to launch: \(error.localizedDescription)")
            return false
        }
        process = child
        self.generation = generation
        guard let writer = PlaybackHelperCommandWriter(handle: input.fileHandleForWriting, onFailure: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.generation == generation else { return }
                self.process?.terminate()
            }
        }) else {
            // Forget the child first so its termination is not reported as a crash to restart.
            self.generation = nil
            process = nil
            child.terminate()
            return false
        }
        commandInput = writer
        // The parent must not retain the child ends: closing our input is the helper's EOF signal.
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        Self.readLines(output.fileHandleForReading, onLine: { [weak self] data in
            guard let event = try? JSONDecoder().decode(PlaybackHelperEvent.self, from: data) else { return }
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                onEvent(event)
            }
        }, onEnd: { [weak self] in
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == generation, self.process?.isRunning == true else { return }
                self.process?.terminate()
            }
        })
        return true
    }

    func send(_ command: PlaybackHelperCommand) {
        commandInput?.send(command)
    }

    /// Intentional shutdown: the termination callback is not reported.
    func terminate() {
        generation = nil
        commandInput?.close()
        commandInput = nil
        if process?.isRunning == true { process?.terminate() }
        process = nil
    }

    deinit {
        // Not reachable for the app's singleton; closing here keeps a discarded instance from leaking a child.
        commandInput?.close()
        if process?.isRunning == true { process?.terminate() }
    }

    /// Must run before SwiftUI/AppDelegate initialization in the helper process.
    static func runHelper() -> Never {
        let protocolFD = dup(STDOUT_FILENO)
        guard protocolFD >= 0, dup2(STDERR_FILENO, STDOUT_FILENO) >= 0 else { exit(EXIT_FAILURE) }
        let helper = PlaybackHelperEngine(output: FileHandle(fileDescriptor: protocolFD, closeOnDealloc: true))
        helper.announceReady()
        readLines(FileHandle.standardInput, onLine: { data in
            guard let command = try? JSONDecoder().decode(PlaybackHelperCommand.self, from: data) else { return }
            DispatchQueue.main.async { helper.perform(command) }
        }, onEnd: {
            DispatchQueue.main.async { helper.shutdown() }
        })
        RunLoop.main.run()
        exit(EXIT_SUCCESS)
    }

    nonisolated private static func readLines(_ handle: FileHandle,
                                              onLine: @escaping @Sendable (Data) -> Void,
                                              onEnd: @escaping @Sendable () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var framer = PlaybackHelperLineFramer()
            var storage = [UInt8](repeating: 0, count: 16_384)
            defer { try? handle.close(); onEnd() }
            do {
                while true {
                    let count = Darwin.read(handle.fileDescriptor, &storage, storage.count)
                    if count < 0, errno == EINTR { continue }
                    guard count > 0 else { return }
                    let bytes = Data(storage.prefix(count))
                    for line in try framer.append(bytes) { onLine(line) }
                }
            } catch { return }
        }
    }
}
