import Foundation
import Darwin

public enum SocketError: Error, CustomStringConvertible {
    case pathTooLong(String), sys(String, Int32), closed, timeout

    public var description: String {
        switch self {
        case .pathTooLong(let p): return "socket path too long: \(p)"
        case .sys(let what, let e): return "\(what): \(String(cString: strerror(e)))"
        case .closed: return "connection closed before a reply"
        case .timeout: return "no reply in time"
        }
    }
}

private func makeAddr(_ path: String) throws -> sockaddr_un {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    let cap = MemoryLayout.size(ofValue: addr.sun_path)
    guard bytes.count < cap else { throw SocketError.pathTooLong(path) }
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        raw.copyBytes(from: bytes)
        raw[bytes.count] = 0
    }
    return addr
}

private func readLine(_ fd: Int32, limit: Int = 4 << 20) throws -> Data {
    var buf = Data()
    var chunk = [UInt8](repeating: 0, count: 65536)
    while true {
        let n = Darwin.read(fd, &chunk, chunk.count)
        if n < 0 {
            if errno == EINTR { continue }
            if errno == EAGAIN || errno == EWOULDBLOCK { throw SocketError.timeout }
            throw SocketError.sys("read", errno)
        }
        if n == 0 { break }
        buf.append(contentsOf: chunk[0..<n])
        if let i = buf.firstIndex(of: 0x0A) { return buf.prefix(upTo: i) }
        if buf.count > limit { break }
    }
    if buf.isEmpty { throw SocketError.closed }
    return buf
}

private func writeAll(_ fd: Int32, _ data: Data) throws {
    try data.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
        var off = 0
        while off < p.count {
            let n = Darwin.write(fd, p.baseAddress! + off, p.count - off)
            if n < 0 { if errno == EINTR { continue }; throw SocketError.sys("write", errno) }
            off += n
        }
    }
}

private func setTimeout(_ fd: Int32, _ seconds: Double) {
    var tv = timeval(tv_sec: Int(seconds), tv_usec: Int32((seconds - Double(Int(seconds))) * 1_000_000))
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
}

/// One request, one reply: newline-terminated JSON.
public enum UnixSocketClient {
    public static func send<Req: Encodable, Res: Decodable>(_ req: Req, to path: String, timeout: Double = 2, as: Res.Type) throws -> Res {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SocketError.sys("socket", errno) }
        defer { close(fd) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setTimeout(fd, timeout)
        var addr = try makeAddr(path)
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard rc == 0 else { throw SocketError.sys("connect \(path)", errno) }
        var data = try LidrunJSON.encoder.encode(req)
        data.append(0x0A)
        try writeAll(fd, data)
        let line = try readLine(fd)
        return try LidrunJSON.decoder.decode(Res.self, from: line)
    }
}

/// Accepts connections on a background thread. Each connection carries one request.
public final class UnixSocketServer {
    public let path: String
    private var fd: Int32 = -1
    private let handler: (Data, uid_t) -> Data
    private let mode: mode_t
    private let queue = DispatchQueue(label: "lidrun.socket.accept")

    /// `handler` gets the request line and the caller's uid, returns the reply line.
    public init(path: String, mode: mode_t = 0o600, handler: @escaping (Data, uid_t) -> Data) {
        self.path = path; self.mode = mode; self.handler = handler
    }

    public func start() throws {
        unlink(path)
        fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SocketError.sys("socket", errno) }
        var addr = try makeAddr(path)
        let rc = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard rc == 0 else { throw SocketError.sys("bind \(path)", errno) }
        chmod(path, mode)
        guard listen(fd, 32) == 0 else { throw SocketError.sys("listen", errno) }
        let listenFD = fd
        queue.async { [weak self] in
            while true {
                let c = accept(listenFD, nil, nil)
                if c < 0 { if errno == EINTR { continue }; if errno == EBADF || errno == EINVAL { return }; continue }
                self?.serve(c)
            }
        }
    }

    private func serve(_ c: Int32) {
        DispatchQueue.global().async { [handler] in
            defer { close(c) }
            var on: Int32 = 1
            setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            setTimeout(c, 5)
            var uid: uid_t = 0, gid: gid_t = 0
            if getpeereid(c, &uid, &gid) != 0 { return }
            guard let line = try? readLine(c) else { return }
            var reply = handler(line, uid)
            reply.append(0x0A)
            try? writeAll(c, reply)
        }
    }

    public func stop() {
        if fd >= 0 { close(fd); fd = -1 }
        unlink(path)
    }
}
