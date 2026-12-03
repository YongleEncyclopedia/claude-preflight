import AppKit
import SwiftUI
import SystemConfiguration

enum CheckState {
    case pending, running, passed(String, Int), failed(String), skipped
}

@MainActor
final class Preflight: ObservableObject {
    @Published var port: String {
        didSet {
            if oldValue != port {
                states = Stage.allCases.map { _ in .pending }
                launchError = nil
            }
        }
    }
    @Published var states = Stage.allCases.map { _ in CheckState.pending }
    @Published var busy = false
    @Published var launchError: String?
    static let clientID = "local.claude.connection"

    init() {
        let proxies = SCDynamicStoreCopyProxies(nil) as? [String: Any]
        let systemPort = (proxies?["SOCKSEnable"] as? Int == 1 && ["127.0.0.1", "localhost"].contains(proxies?["SOCKSProxy"] as? String ?? ""))
            ? proxies?["SOCKSPort"] as? Int : nil
        port = UserDefaults.standard.string(forKey: "proxyPort") ?? String(systemPort ?? 10808)
    }

    var passed: Bool { states.allSatisfy { if case .passed = $0 { return true }; return false } }
    var failedStage: Stage? { Stage.allCases.first { if case .failed = states[$0.rawValue] { return true }; return false } }

    func run() async {
        guard !busy, let value = Diagnostics.port(from: port) else { return }
        busy = true
        defer { busy = false }
        UserDefaults.standard.set(port, forKey: "proxyPort")
        states = Stage.allCases.map { _ in .pending }
        launchError = nil
        for stage in Stage.allCases {
            states[stage.rawValue] = .running
            let start = ProcessInfo.processInfo.systemUptime
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try Diagnostics.check(stage, port: value)
                }.value
                let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                states[stage.rawValue] = .passed(result, ms)
            } catch {
                states[stage.rawValue] = .failed(error.localizedDescription)
                for next in Stage.allCases where next.rawValue > stage.rawValue { states[next.rawValue] = .skipped }
                return
            }
        }
    }

    func openClient() async {
        guard passed else { return }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.clientID) else {
            launchError = "未找到「Claude 连接」。请先安装现有 Mac 客户端。"
            return
        }
        do {
            _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
            launchError = nil
        } catch {
            launchError = "打开客户端失败。请在 Finder 的「应用程序」中确认它可以启动。"
        }
    }
}

struct Dashboard: View {
    @StateObject private var model = Preflight()
    @Environment(\.colorScheme) private var scheme
    private let accent = Color(red: 0.12, green: 0.46, blue: 0.39)
    private var tint: Color { scheme == .dark ? .mint : accent }
    private var title: String {
        if model.busy { return "正在检查连接" }
        if model.passed { return "代理自检通过" }
        if let stage = model.failedStage { return "\(stage.title)检查失败" }
        return "准备检查连接"
    }
    private var symbol: String {
        if model.busy { return "waveform.path.ecg" }
        if model.passed { return "checkmark.circle" }
        if model.failedStage != nil { return "exclamationmark.triangle" }
        return "point.3.connected.trianglepath.dotted"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(tint)
                Text("Claude 连接自检").font(.headline)
                Spacer()
                Text("SOCKS5").font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                Image(systemName: symbol).font(.system(size: 32, weight: .medium))
                    .frame(width: 58, height: 58).background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 7) {
                    Text(title).font(.system(size: 26, weight: .semibold))
                    Text(model.passed ? "可打开客户端，使用相同的代理端口建立连接。" :
                            (model.failedStage == nil ? "检查本机代理、美国出口与 Google HTTPS。" : "请按下方提示调整配置，然后重新检查。"))
                        .font(.callout)
                }
                Spacer()
            }
            .foregroundStyle(.white).padding(20)
            .background(model.failedStage == nil ? Color(red: 0.12, green: 0.29, blue: 0.26) : Color(red: 0.43, green: 0.25, blue: 0.17),
                        in: RoundedRectangle(cornerRadius: 15))

            HStack(spacing: 10) {
                Text("本机代理端口").font(.headline)
                Spacer()
                Text("127.0.0.1").font(.body.monospaced()).foregroundStyle(.secondary)
                TextField("端口", text: $model.port).font(.body.monospacedDigit()).frame(width: 75)
                    .accessibilityLabel("本机代理端口").disabled(model.busy)
            }
            if Diagnostics.port(from: model.port) == nil {
                Text("请输入 1 到 65535 之间的整数端口。").font(.callout).foregroundStyle(.red)
            }

            VStack(spacing: 0) {
                ForEach(Stage.allCases, id: \.rawValue) { stage in
                    row(stage, model.states[stage.rawValue])
                    if stage != .https { Divider().padding(.leading, 54) }
                }
            }
            .padding(.vertical, 3)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(.primary.opacity(0.10)))
            Text("分流时，请让检测站点与客户端网关使用同一节点。")
                .font(.callout).foregroundStyle(.secondary)
            if let error = model.launchError { Text(error).font(.callout).foregroundStyle(.red) }
            HStack {
                if model.passed {
                    Button("重新检查") { Task { await model.run() } }
                    Spacer()
                    Button("打开 Claude 连接") { Task { await model.openClient() } }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                } else {
                    Spacer()
                    Button(model.busy ? "检查中…" : model.failedStage == nil ? "开始自检" : "重新检查") {
                        Task { await model.run() }
                    }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    .disabled(model.busy || Diagnostics.port(from: model.port) == nil)
                }
            }.controlSize(.large)
        }
        .padding(24).frame(width: 620).fixedSize(horizontal: false, vertical: true)
        .tint(tint).background(Color(nsColor: .windowBackgroundColor))
    }

    private func row(_ stage: Stage, _ state: CheckState) -> some View {
        let icon: String
        let text: String
        let status: String
        let color: Color
        switch state {
        case .pending: (icon, text, status, color) = ("circle", stage.detail, "待检查", .secondary)
        case .running: (icon, text, status, color) = ("ellipsis.circle", stage.detail, "检查中", tint)
        case .passed(let result, let ms): (icon, text, status, color) = ("checkmark.circle.fill", result, "\(ms) ms", tint)
        case .failed(let error): (icon, text, status, color) = ("exclamationmark.circle.fill", error, "失败", .red)
        case .skipped: (icon, text, status, color) = ("minus.circle", stage.detail, "已跳过", .secondary)
        }
        return HStack(spacing: 14) {
            Image(systemName: icon).font(.title2).foregroundStyle(color).frame(width: 26)
            VStack(alignment: .leading, spacing: 5) {
                Text(stage.title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(status).font(.caption.monospacedDigit()).foregroundStyle(color)
        }
        .padding(.horizontal, 16).padding(.vertical, 14).accessibilityElement(children: .combine)
    }
}

@main
struct ClaudePreflight: App {
    var body: some Scene {
        Window("Claude 连接自检", id: "main") { Dashboard() }
            .windowResizability(.contentSize)
    }
}
