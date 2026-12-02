import Cocoa
import SwiftUI
import UniformTypeIdentifiers

typealias Object = [String: Any]

struct Flow: Identifiable {
    let id: UUID
    var entry: Object
    init(_ entry: Object, imported: Bool = false) {
        self.entry = entry
        id = imported ? UUID() : UUID(uuidString: entry["_id"] as? String ?? "") ?? UUID()
    }
    var req: Object { entry["request"] as? Object ?? [:] }
    var res: Object { entry["response"] as? Object ?? [:] }
    var content: Object { res["content"] as? Object ?? [:] }
    var post: Object { req["postData"] as? Object ?? [:] }
    var url: String { req["url"] as? String ?? "" }
    var host: String { URLComponents(string: url)?.host ?? "未知域名" }
    var app: String { entry["_app"] as? String ?? "未标记客户端" }
    var method: String { req["method"] as? String ?? "" }
    var status: Int { res["status"] as? Int ?? 0 }
    var failed: Bool { status == 0 || status >= 400 || res["_error"] is String }
    var duration: Double { entry["time"] as? Double ?? 0 }
    var size: Int { (res["bodySize"] as? Int).flatMap { $0 >= 0 ? $0 : nil } ?? content["size"] as? Int ?? 0 }
    var note: String { entry["comment"] as? String ?? "" }
    var frames: [Object] { entry["_webSocketMessages"] as? [Object] ?? [] }
    var isWS: Bool { entry["_webSocketMessages"] != nil || status == 101 }
    var timings: [String:Double] { entry["timings"] as? [String:Double] ?? [:] }
    var stamp: String { entry["startedDateTime"] as? String ?? "" }
    var mime: String { content["mimeType"] as? String ?? "" }
    static func byteString(_ n: Int) -> String {
        if n < 1024 { return "\(n) B" }
        return ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)
    }
}

final class Session: ObservableObject {
    @Published var live: [Flow] = []
    @Published var opened: [Flow] = []
    @Published var fileName: String?
    @Published var viewingFile = false
    @Published var selection = Set<UUID>()
    @Published var group = "全部"
    @Published var filter = "全部"
    @Published var search = ""
    @Published var running = false
    @Published var endpoint = ""
    @Published var caPath = ""
    @Published var errorMessage: String?
    @Published var eviction = false
    @Published var targets = UserDefaults.standard.string(forKey:"targets") ?? "3000,8000,8080"
    @Published var tls = false
    @Published var upstreamCA: URL?
    @Published var fields = UserDefaults.standard.string(forKey:"fields") ?? "customer_email"
    var proc: Process?
    var dirtyFile = false
    var python: URL { Self.resolvePython() }
    static func resolvePython() -> URL {
        let fm = FileManager.default
        var candidates: [String] = []
        if let env = ProcessInfo.processInfo.environment["TRACE_PYTHON"], !env.isEmpty {
            candidates.append(env)
        }
        if let pref = UserDefaults.standard.string(forKey: "pythonPath"), !pref.isEmpty {
            candidates.append(pref)
        }
        candidates += [
            "/opt/homebrew/opt/python@3.13/bin/python3.13",
            "/usr/local/opt/python@3.13/bin/python3.13",
            "/Library/Frameworks/Python.framework/Versions/3.13/bin/python3.13",
        ]
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                candidates.append(String(dir) + "/python3.13")
            }
        }
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return URL(fileURLWithPath: "/opt/homebrew/opt/python@3.13/bin/python3.13")
    }
    var flows: [Flow] { viewingFile ? opened : live }
    var shown: [Flow] { flows.filter { f in
        guard group == "全部" || group == "domain/"+f.host || group == "app/"+f.app || (group == "已标注" && !f.note.isEmpty) else { return false }
        switch filter {
        case "失败": if !f.failed { return false }
        case "慢请求": if f.duration < 200 { return false }
        case "HTTP": if !f.url.lowercased().hasPrefix("http://") || f.isWS { return false }
        case "HTTPS": if !f.url.lowercased().hasPrefix("https://") { return false }
        case "JSON": if !f.mime.lowercased().contains("json") { return false }
        case "表单": if !(f.post["mimeType"] as? String ?? "").contains("form") { return false }
        case "媒体": if !f.mime.hasPrefix("image/") { return false }
        case "WebSocket": if !f.isWS { return false }
        default: break
        }
        return search.isEmpty || [f.method,f.url,String(f.status),f.app,f.note].contains { $0.localizedCaseInsensitiveContains(search) }
    }}
    var selected: [Flow] { shown.filter { selection.contains($0.id) } }
    func changeScope(file: Bool) {
        viewingFile = file
        group = "全部"; filter = "全部"; search = ""; selection.removeAll()
    }
    func fail(_ message: String) { errorMessage = message }
    func toggle() {
        if let proc { if proc.isRunning { proc.terminate() }; return }
        let ports = targets.components(separatedBy: ",").map { $0.trimmingCharacters(in:.whitespaces) }
        guard !ports.isEmpty, ports.allSatisfy({ Int($0).map { (1...65535).contains($0) } == true }) else {
            fail("请填入测试服务监听的端口，多个端口用英文逗号隔开。"); return
        }
        guard let script = Bundle.main.url(forResource:"engine", withExtension:"py") else { fail("应用缺少代理引擎。"); return }
        UserDefaults.standard.set(ports.joined(separator:","), forKey:"targets")
        let p = Process(), out = Pipe(), err = Pipe()
        p.executableURL = python
        p.arguments = ["-I","-B",script.path,"--targets",ports.joined(separator:",")]
        if tls {
            p.arguments?.append("--tls")
            if let upstreamCA { p.arguments? += ["--upstream-ca",upstreamCA.path] }
        }
        p.standardOutput = out; p.standardError = err
        do { try p.run() } catch { fail("启动失败。\(error.localizedDescription)"); return }
        proc = p; running = true; endpoint = ""; changeScope(file:false)
        let drained = DispatchGroup()
        drained.enter()
        DispatchQueue.global(qos:.utility).async { [weak self] in
            defer { drained.leave() }
            var buffer = Data()
            while true {
                let chunk = out.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let nl = buffer.firstIndex(of:10) {
                    let data = Data(buffer[..<nl]); buffer.removeSubrange(...nl)
                    guard let event = try? JSONSerialization.jsonObject(with:data) as? Object else { continue }
                    DispatchQueue.main.async { [weak self] in self?.event(event, process:p) }
                }
            }
        }
        DispatchQueue.global(qos:.utility).async { [weak self] in
            // Drain stderr concurrently, and keep only a short diagnostic.
            var diagnostic = Data()
            while true {
                let piece = err.fileHandleForReading.availableData
                if piece.isEmpty { break }
                diagnostic.append(piece); diagnostic = Data(diagnostic.suffix(4096))
            }
            p.waitUntilExit()
            drained.wait()
            let reason = String(decoding:diagnostic, as:UTF8.self)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.proc === p else { return }
                self.running = false; self.proc = nil; self.endpoint = ""; self.caPath = ""
                if p.terminationStatus != 0 { self.fail("代理已退出。\(reason.suffix(400))") }
            }
        }
    }
    private func event(_ event: Object, process: Process) {
        guard proc === process else { return }
        if let port = event["ready"] as? Int {
            endpoint = "127.0.0.1:\(port)"; caPath = event["ca"] as? String ?? ""
        } else if let entry = event["entry"] as? Object {
            let f = Flow(entry)
            if let idx = live.firstIndex(where: { $0.id == f.id }) {
                var update = f; update.entry["comment"] = live[idx].entry["comment"]; live[idx] = update
            } else {
                live.append(f)
                if live.count > 500 { let id = live.removeFirst().id; selection.remove(id); eviction = true }
            }
        }
    }
    func annotate(_ text: String, id: UUID) {
        if viewingFile, let i = opened.firstIndex(where: { $0.id == id }) {
            opened[i].entry["comment"] = text; dirtyFile = true
        } else if !viewingFile, let i = live.firstIndex(where: { $0.id == id }) { live[i].entry["comment"] = text }
    }
    func openPanel() {
        let p = NSOpenPanel(); p.allowedContentTypes = [UTType(filenameExtension:"har") ?? .json, .json]
        if p.runModal() == .OK, let url = p.url { load(url) }
    }
    func load(_ url: URL) {
        do {
            guard try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0 <= 100_000_000 else { throw Message("会话超过 100 MB。") }
            let obj = try JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? Object
            guard let log = obj?["log"] as? Object, let rows = log["entries"] as? [Object],
                  rows.allSatisfy({ r in let q = r["request"] as? Object; let s = r["response"] as? Object
                      return q?["url"] is String && q?["method"] is String && s?["status"] is Int
                  }) else { throw Message("文件缺少有效的 HAR 请求或响应，当前会话已保留。") }
            if dirtyFile {
                let a = NSAlert(); a.messageText = "放弃上一个文件的标注？"; a.addButton(withTitle:"取消"); a.addButton(withTitle:"放弃并打开")
                if a.runModal() != .alertSecondButtonReturn { return }
            }
            opened = rows.map { Flow($0, imported:true) }; dirtyFile = false
            fileName = url.lastPathComponent; changeScope(file:true)
        } catch { fail(error.localizedDescription) }
    }
    func archive() throws -> Data {
        try JSONSerialization.data(withJSONObject:["log":["version":"1.2","creator":["name":"本机请求台","version":"1.0"],"entries":flows.map(\.entry)]],options:[.prettyPrinted,.sortedKeys])
    }
    func save(share: Bool) {
        let panel = NSSavePanel(); panel.canCreateDirectories = true
        panel.nameFieldStringValue = share ? "调试记录-脱敏.har" : "调试记录-本地.har"
        panel.title = share ? "导出脱敏 HAR" : "保存本地会话（包含原始正文和标注）"
        if share {
            let inp = NSTextField(string:fields); inp.frame.size = NSSize(width:300,height:23)
            let stack = NSStackView(views:[NSTextField(labelWithString:"额外遮蔽字段"),inp])
            panel.accessoryView = stack
            guard panel.runModal() == .OK, let url = panel.url else { return }
            fields = inp.stringValue; UserDefaults.standard.set(fields,forKey:"fields")
            do {
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                defer { try? FileManager.default.removeItem(at:folder) }
                let local = folder.appendingPathComponent("source"), safe = folder.appendingPathComponent("share")
                try archive().write(to:local,options:.atomic)
                guard let script = Bundle.main.url(forResource:"share",withExtension:"py") else { throw Message("缺少脱敏模块。") }
                let runner = Process(); runner.executableURL = python
                runner.arguments = ["-I","-B",script.path,local.path,safe.path,fields]; runner.standardError = FileHandle.nullDevice
                try runner.run(); runner.waitUntilExit()
                guard runner.terminationStatus == 0 else { throw Message("脱敏失败，没有写入目标文件。") }
                try Data(contentsOf:safe).write(to:url,options:.atomic)
            } catch { fail(error.localizedDescription) }
        } else if panel.runModal() == .OK, let url = panel.url {
            do { try archive().write(to:url,options:.atomic); if viewingFile { dirtyFile = false } }
            catch { fail(error.localizedDescription) }
        }
    }
}

struct Message: LocalizedError {
    var errorDescription: String? { text }
    let text: String
    init(_ text: String) { self.text = text }
}
