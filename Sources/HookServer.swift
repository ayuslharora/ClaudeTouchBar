import Foundation

/// Receives Claude Code hook events on a private Unix socket (~/.claudetouchbar/sock).
/// Nothing leaves this Mac; the relay script just pipes the hook JSON into the socket.
final class HookServer {
    static let dir = NSHomeDirectory() + "/.claudetouchbar"
    static let path = dir + "/sock"

    var onEvent: (([String: Any]) -> Void)?
    private var fd: Int32 = -1
    private var source: DispatchSourceRead?

    @discardableResult
    func start() -> Bool {
        try? FileManager.default.createDirectory(atPath: Self.dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        unlink(Self.path)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutablePointer(to: &addr.sun_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: 104) { _ = strncpy($0, Self.path, 103) }
        }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0 else { return false }
        chmod(Self.path, 0o600)
        guard listen(fd, 8) == 0 else { return false }

        let src = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "hooks"))
        src.setEventHandler { [weak self] in self?.acceptOne() }
        src.resume()
        source = src
        return true
    }

    private func acceptOne() {
        let client = accept(fd, nil, nil)
        guard client >= 0 else { return }
        var tv = timeval(tv_sec: 0, tv_usec: 500_000)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 8192)
        while data.count < 1_000_000 {
            let n = read(client, &buf, buf.count)
            if n <= 0 { break }
            data.append(buf, count: n)
        }
        close(client)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        DispatchQueue.main.async { [weak self] in self?.onEvent?(obj) }
    }

    func stop() {
        source?.cancel()
        if fd >= 0 { close(fd) }
        unlink(Self.path)
    }
}
