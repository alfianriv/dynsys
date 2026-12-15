import Foundation
import Network

/// Tiny HTTP/1.1 server for hook/webhook POSTs. One request per connection.
@MainActor
final class HTTPServer {
    struct Request {
        let method: String
        let path: String
        let headers: [String: String] // lowercased names
        let body: Data

        var json: [String: Any]? { try? JSONSerialization.jsonObject(with: body) as? [String: Any] }
    }

    private var listener: NWListener?
    private let handler: @MainActor (Request) -> Int // returns HTTP status

    /// `localOnly`: loopback only. Otherwise reachable on the LAN.
    init?(port: UInt16, localOnly: Bool, handler: @escaping @MainActor (Request) -> Int) {
        self.handler = handler
        let params = NWParameters.tcp
        params.acceptLocalOnly = localOnly
        guard let p = NWEndpoint.Port(rawValue: port), let l = try? NWListener(using: params, on: p) else { return nil }
        l.newConnectionHandler = { [weak self] c in
            MainActor.assumeIsolated { self?.accept(c) }
        }
        l.start(queue: .main)
        listener = l
    }

    func stop() { listener?.cancel() }

    private func accept(_ c: NWConnection) {
        c.start(queue: .main)
        receive(c, Data())
    }

    private func receive(_ c: NWConnection, _ buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            MainActor.assumeIsolated {
                var buf = buffer
                if let data { buf.append(data) }
                if let req = Self.parse(buf), let self {
                    let status = self.handler(req)
                    let reply = "HTTP/1.1 \(status) \(status < 300 ? "OK" : "Error")\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    c.send(content: Data(reply.utf8), completion: .contentProcessed { _ in c.cancel() })
                } else if done || error != nil || buf.count > 2_000_000 {
                    c.cancel()
                } else {
                    self?.receive(c, buf)
                }
            }
        }
    }

    /// Returns the request once the full body (per Content-Length) has arrived.
    nonisolated static func parse(_ d: Data) -> Request? {
        guard let sep = d.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: d[..<sep.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let start = lines.first?.split(separator: " ") ?? []
        guard start.count >= 2 else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = Int(headers["content-length"] ?? "") ?? 0
        let body = d[sep.upperBound...]
        guard body.count >= length else { return nil }

        let path = start[1].split(separator: "?", maxSplits: 1).first.map(String.init) ?? "/"
        return Request(method: String(start[0]), path: path, headers: headers, body: Data(body.prefix(length)))
    }

    #if DEBUG
    nonisolated static func selfCheck() {
        let r = parse(Data("POST /notify?x=1 HTTP/1.1\r\nAuthorization: Bearer t\r\nContent-Length: 2\r\n\r\n{}".utf8))
        assert(r?.path == "/notify" && r?.headers["authorization"] == "Bearer t" && r?.body == Data("{}".utf8), "HTTP parse broke")
        assert(parse(Data("POST /x HTTP/1.1\r\nContent-Length: 5\r\n\r\n{}".utf8)) == nil, "partial body accepted")
    }
    #endif
}
