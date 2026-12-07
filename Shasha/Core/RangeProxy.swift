import Foundation
import Network

/// Local HTTP relay for VLC on Apple TV.
///
/// Some stream hosts (e.g. Cloudflare-worker links from the server) only answer *bounded* byte ranges
/// ("bytes=0-8388607") and reject the open-ended "bytes=0-" that VLC 3 always sends (HTTP 403).
/// VLC talks to this relay on localhost; the relay fetches the file upstream in 8 MB pieces
/// (two in flight) and streams them back as one continuous response.
final class RangeProxy: @unchecked Sendable {
    static let shared = RangeProxy()

    private let chunk: Int64 = 8 * 1024 * 1024
    private let queue = DispatchQueue(label: "aztv.rangeproxy")
    private var listener: NWListener?
    private var port: UInt16 = 0
    private var targets: [String: URL] = [:]
    private let lock = NSLock()
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        config.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: config)
    }()

    /// A localhost URL that VLC can read the remote file through (or the original if the relay can't start).
    func wrap(_ url: URL) -> URL {
        guard url.scheme?.hasPrefix("http") == true, startIfNeeded() else { return url }
        let key = UUID().uuidString
        lock.lock(); targets[key] = url; lock.unlock()
        let ext = url.pathExtension.isEmpty ? "mkv" : url.pathExtension
        return URL(string: "http://127.0.0.1:\(port)/\(key).\(ext)") ?? url
    }

    private func startIfNeeded() -> Bool {
        if listener != nil, port != 0 { return true }
        guard let listener = try? NWListener(using: .tcp, on: .any) else { return false }
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { [weak self] state in
            if case .ready = state { self?.port = listener.port?.rawValue ?? 0; ready.signal() }
            if case .failed = state { ready.signal() }
        }
        listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
        listener.start(queue: queue)
        _ = ready.wait(timeout: .now() + 2)
        guard port != 0 else { listener.cancel(); return false }
        self.listener = listener
        return true
    }

    // MARK: - Connection handling

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        readHeader(conn, buffer: Data())
    }

    private func readHeader(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, done, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let header = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                Task { await self.serve(conn, header: header) }
            } else if done || error != nil || buffer.count > 64 * 1024 {
                conn.cancel()
            } else {
                self.readHeader(conn, buffer: buffer)
            }
        }
    }

    private func serve(_ conn: NWConnection, header: String) async {
        let lines = header.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        let isHead = parts.first == "HEAD"
        let key = parts.count > 1 ? String(parts[1].dropFirst().split(separator: ".").first ?? "") : ""
        lock.lock(); let target = targets[key]; lock.unlock()
        guard let target else { return finish(conn, status: "404 Not Found") }

        var start: Int64 = 0
        var requestedEnd: Int64?
        if let range = lines.first(where: { $0.lowercased().hasPrefix("range:") }),
           let spec = range.split(separator: "=").last {
            let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
            start = Int64(bounds.first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "") ?? 0
            if bounds.count > 1 { requestedEnd = Int64(bounds[1].trimmingCharacters(in: .whitespaces)) }
        }

        // First piece also tells us the total size.
        guard let first = await fetch(target, from: start, to: min(start + chunk - 1, requestedEnd ?? .max)),
              let total = first.total else { return finish(conn, status: "502 Bad Gateway") }
        let end = min(requestedEnd ?? (total - 1), total - 1)
        let length = end - start + 1
        let head = "HTTP/1.1 206 Partial Content\r\n"
            + "Content-Type: video/x-matroska\r\n"
            + "Accept-Ranges: bytes\r\n"
            + "Content-Range: bytes \(start)-\(end)/\(total)\r\n"
            + "Content-Length: \(length)\r\n"
            + "Connection: close\r\n\r\n"
        guard await send(conn, Data(head.utf8)), !isHead else { return conn.cancel() }
        guard await send(conn, first.data) else { return conn.cancel() }

        // Remaining pieces: keep up to 4 downloading ahead while earlier ones are sent (4K remuxes need ~10 MB/s).
        var offset = start + Int64(first.data.count)
        var nextFetch = offset
        var pending: [Task<Piece?, Never>] = []
        func fill() {
            while pending.count < 4 && nextFetch <= end {
                pending.append(prefetch(target, nextFetch, end))
                nextFetch += chunk
            }
        }
        fill()
        while !pending.isEmpty {
            let task = pending.removeFirst()
            guard let piece = await task.value, !piece.data.isEmpty else { break }
            offset += Int64(piece.data.count)
            guard await send(conn, piece.data) else { break }
            fill()
        }
        pending.forEach { $0.cancel() }
        conn.cancel()
    }

    private struct Piece { let data: Data; let total: Int64? }

    private func prefetch(_ url: URL, _ from: Int64, _ end: Int64) -> Task<Piece?, Never> {
        Task { await fetch(url, from: from, to: min(from + chunk - 1, end)) }
    }

    private func fetch(_ url: URL, from: Int64, to: Int64, attempt: Int = 0) async -> Piece? {
        var request = URLRequest(url: url)
        request.setValue("bytes=\(from)-\(to)", forHTTPHeaderField: "Range")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return attempt < 2 ? await fetch(url, from: from, to: to, attempt: attempt + 1) : nil
            }
            var total: Int64?
            if let range = http.value(forHTTPHeaderField: "Content-Range"), let slash = range.split(separator: "/").last {
                total = Int64(slash)
            } else if http.statusCode == 200 {
                total = Int64(data.count)
            }
            return Piece(data: data, total: total)
        } catch {
            if Task.isCancelled { return nil }
            return attempt < 2 ? await fetch(url, from: from, to: to, attempt: attempt + 1) : nil
        }
    }

    private func send(_ conn: NWConnection, _ data: Data) async -> Bool {
        await withCheckedContinuation { continuation in
            conn.send(content: data, completion: .contentProcessed { error in
                continuation.resume(returning: error == nil)
            })
        }
    }

    private func finish(_ conn: NWConnection, status: String) {
        let response = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in conn.cancel() })
    }
}
