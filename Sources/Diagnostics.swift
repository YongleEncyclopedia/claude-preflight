import Foundation
import Network

enum Stage: Int, CaseIterable {
    case proxy, region, https

    var title: String {
        switch self {
        case .proxy: "本机代理"
        case .region: "出口地区"
        case .https: "HTTPS 连通性"
        }
    }

    var detail: String {
        switch self {
        case .proxy: "与本机 SOCKS5 服务握手"
        case .region: "通过代理查询 Cloudflare 识别的国家或地区"
        case .https: "通过同一代理访问 Google"
        }
    }
}

struct DiagnosticFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Diagnostics {
    static func port(from text: String) -> UInt16? {
        guard !text.isEmpty, text.utf8.allSatisfy({ (48...57).contains($0) }),
              let port = UInt16(text), port > 0 else { return nil }
        return port
    }

    static func check(_ stage: Stage, port: UInt16) throws -> String {
        switch stage {
        case .proxy:
            try handshake(port: port)
            return "127.0.0.1:\(port) 已接受 SOCKS5 握手"
        case .region:
            let response = try request("https://www.cloudflare.com/cdn-cgi/trace", port: port)
            guard response.status == 200 else {
                throw DiagnosticFailure("Cloudflare 返回 HTTP \(response.status)。请检查节点分流后重试。")
            }
            let country = try countryCode(in: response.body)
            guard country == "US" else {
                throw DiagnosticFailure("Cloudflare 识别为 \(country)。请选择美国节点，并检查分流规则。")
            }
            return "Cloudflare 识别为美国（US）"
        case .https:
            let response = try request("https://www.google.com/generate_204", port: port, discardBody: true)
            guard response.status == 204 else {
                throw DiagnosticFailure("Google 返回 HTTP \(response.status)，预期为 204。请检查分流或网络登录页。")
            }
            return "Google 已通过 HTTPS 返回 204"
        }
    }

    static func countryCode(in trace: String) throws -> String {
        let values = trace.split(whereSeparator: \.isNewline).filter { $0.hasPrefix("loc=") }
        if values.count == 1 {
            let code = values[0].dropFirst(4)
            if code.utf8.count == 2, code.utf8.allSatisfy({ (65...90).contains($0) }) {
                return String(code)
            }
        }
        throw DiagnosticFailure("检测站没有返回有效地区。请检查代理分流后重试。")
    }

    // Call from a background thread. All connection events, including timeout, run on one queue.
    private static func handshake(port: UInt16) throws {
        guard let endpoint = NWEndpoint.Port(rawValue: port), port > 0 else {
            throw DiagnosticFailure("端口无效。")
        }
        let queue = DispatchQueue(label: "preflight.socks5")
        let connection = NWConnection(host: "127.0.0.1", port: endpoint, using: .tcp)
        let done = DispatchSemaphore(value: 0)
        var outcome: Result<Void, DiagnosticFailure>?
        func finish(_ value: Result<Void, DiagnosticFailure>) {
            guard outcome == nil else { return }
            outcome = value
            connection.stateUpdateHandler = nil
            connection.cancel()
            done.signal()
        }

        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                connection.send(content: Data([5, 1, 0]), completion: .contentProcessed { error in
                    guard error == nil else {
                        finish(.failure(DiagnosticFailure("代理提前断开。请核对 SOCKS5 端口。")))
                        return
                    }
                    connection.receive(minimumIncompleteLength: 2, maximumLength: 2) { data, _, _, _ in
                        if data == Data([5, 0]) {
                            finish(.success(()))
                        } else {
                            finish(.failure(DiagnosticFailure("握手失败。请选择支持免认证 SOCKS5 的本机端口或混合端口。")))
                        }
                    }
                })
            case .failed, .waiting:
                finish(.failure(DiagnosticFailure("无法连接此端口。请启动代理软件，并核对其 SOCKS5 或混合端口。")))
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 4) {
            finish(.failure(DiagnosticFailure("本机代理握手超时。请确认代理软件正在监听此端口。")))
        }
        done.wait()
        try queue.sync { try outcome!.get() }
    }

    private static func request(_ url: String, port: UInt16, discardBody: Bool = false) throws -> (status: Int, body: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        process.environment = ["LC_ALL": "C"]
        var args = ["--disable", "--silent", "--noproxy", "", "--socks5-hostname", "127.0.0.1:\(port)",
                    "--proto", "=https", "--connect-timeout", "5", "--max-time", "10",
                    "--max-filesize", "65536", "--write-out", "\n%{http_code}"]
        if discardBody { args += ["--output", "/dev/null"] }
        process.arguments = args + [url]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw DiagnosticFailure("无法启动系统 curl。") }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let reason: String
            switch process.terminationStatus {
            case 28: reason = "请求超时"
            case 35, 60: reason = "TLS 握手或证书验证失败"
            case 97: reason = "代理无法转发请求"
            default: reason = "请求失败（curl \(process.terminationStatus)）"
            }
            throw DiagnosticFailure("\(reason)。请检查节点连接和域名分流。")
        }
        let text = String(decoding: data, as: UTF8.self)
        guard let split = text.lastIndex(of: "\n"), let status = Int(text[text.index(after: split)...]) else {
            throw DiagnosticFailure("未收到有效的 HTTP 状态。")
        }
        return (status, String(text[..<split]))
    }
}
