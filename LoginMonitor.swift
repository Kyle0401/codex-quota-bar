import Foundation
import Darwin

/// Detect login replacement, sign-out and in-place writes using metadata only.
/// O_EVTONLY grants an event descriptor, not a readable handle to the login.
@MainActor
final class LoginMonitor {
    private struct Stamp: Equatable {
        let device: dev_t
        let inode: ino_t
        let modified: timespec
        let changed: timespec
        init?(_ url: URL) {
            var value = stat()
            guard stat(url.path, &value) == 0 else { return nil }
            device = value.st_dev
            inode = value.st_ino
            modified = value.st_mtimespec
            changed = value.st_ctimespec
        }
        static func == (a: Self, b: Self) -> Bool {
            a.device == b.device && a.inode == b.inode &&
            a.modified.tv_sec == b.modified.tv_sec && a.modified.tv_nsec == b.modified.tv_nsec &&
            a.changed.tv_sec == b.changed.tv_sec && a.changed.tv_nsec == b.changed.tv_nsec
        }
    }

    private let file: URL
    private var observed: Stamp?
    private var watch: DispatchSourceFileSystemObject?
    var onChange: (() -> Void)?
    var hasFile: Bool { observed != nil }

    init(home: URL? = nil) {
        let env = ProcessInfo.processInfo.environment
        let directory = home ?? env["CODEX_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        file = directory.appendingPathComponent("auth.json")
        observed = Stamp(file)
    }

    func start() {
        arm()
        _ = check()
    }

    /// Also run at request and response boundaries. This closes the race
    /// between the file change, the filesystem notification, and a late reply.
    @discardableResult
    func check() -> Bool {
        let current = Stamp(file)
        guard current != observed else { return false }
        observed = current
        arm()
        onChange?()
        return true
    }

    private func arm() {
        stop()
        let target = hasFile ? file : file.deletingLastPathComponent()
        let fd = open(target.path, O_EVTONLY | O_CLOEXEC)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .attrib, .delete, .rename, .revoke], queue: .main)
        source.setEventHandler { [weak self] in self?.check() }
        source.setCancelHandler { _ = close(fd) }
        watch = source
        source.resume()
    }

    func stop() {
        watch?.cancel()
        watch = nil
    }
}
