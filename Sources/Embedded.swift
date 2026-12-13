import SwiftUI

// All service I/O and continuations are owned by the serial queue.
final class Embedded: @unchecked Sendable {
    static let shared = Embedded()
    private let queue = DispatchQueue(label:"tide.api")
    private var process:Process?
    private var input:FileHandle?
    private var running = UUID()
    private var pending = [String:CheckedContinuation<Data,Error>]()
    private func finish(_ token:UUID) {
        guard token == running else { return }
        process = nil
        input = nil
        for request in pending.values { request.resume(throwing:Problem("内置服务已退出，请重试")) }
        pending.removeAll()
        DispatchQueue.main.async { NotificationCenter.default.post(name:Notification.Name("TideServiceEnded"),object:nil) }
    }
    private func start() throws {
        if process?.isRunning == true { return }
        guard let root = Bundle.main.resourceURL else { throw Problem("缺少服务资源") }
        let child = Process(), reader = Pipe(), writer = Pipe()
        child.executableURL = root.deletingLastPathComponent().appendingPathComponent("Helpers/node")
        child.arguments = [root.appendingPathComponent("Service/bridge.cjs").path]
        child.environment = ["TMPDIR":NSTemporaryDirectory(),"PATH":"/usr/bin:/bin","DOTENV_CONFIG_QUIET":"true"]
        child.standardOutput = reader
        child.standardInput = writer
        child.standardError = FileHandle.nullDevice
        try child.run()
        running = UUID()
        let token = running
        process = child
        input = writer.fileHandleForWriting
        DispatchQueue.global(qos:.utility).async {
            var buffer = Data()
            let handle = reader.fileHandleForReading
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of:10) {
                    let line = Data(buffer[..<end])
                    buffer.removeSubrange(...end)
                    self.queue.async { self.receive(line) }
                }
                if buffer.count > 8_000_000 { child.terminate();break }
            }
            self.queue.async { self.finish(token) }
        }
    }
    private func receive(_ line:Data) {
        guard let msg = try? JSONSerialization.jsonObject(with:line) as? [String:Any],
              let id = msg["id"] as? String,let reply = pending.removeValue(forKey:id) else { return }
        guard let obj = msg["body"],JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject:obj) else {
            reply.resume(throwing:Problem("网易云 API 请求未成功"));return
        }
        reply.resume(returning:data)
    }
    func call(_ route:String,_ args:[String:String] = [:]) async throws -> Data {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { reply in
            queue.async {
                let id = UUID().uuidString
                do {
                    try self.start()
                    var data = try JSONSerialization.data(withJSONObject:["id":id,"route":route,"args":args])
                    data.append(10)
                    self.pending[id] = reply
                    try self.input?.write(contentsOf:data)
                    self.queue.asyncAfter(deadline:.now()+16) {
                        self.pending.removeValue(forKey:id)?.resume(throwing:Problem("内置服务响应超时"))
                    }
                } catch {
                    self.pending[id] = nil
                    reply.resume(throwing:error)
                }
            }
        }
    }
}

struct AccountPanel:View {
    @ObservedObject var player:Player
    @Environment(\.dismiss) var dismiss
    @State private var qr:NSImage?
    @State private var hint = "正在获取二维码…"
    @State private var attempt = UUID()
    var body:some View {
        VStack(spacing:16) {
            Text("网易云音乐扫码登录").font(.title2.bold())
            if let qr { Image(nsImage:qr).interpolation(.none).resizable().frame(width:220,height:220) }
            Text(hint)
            Text("仅本次运行有效，登录后按账号权限播放。").foregroundStyle(.secondary)
            HStack {
                Button("刷新二维码"){ attempt = UUID() }
                Button("关闭"){ dismiss() }
            }
        }.frame(width:400,height:410)
        .task(id:attempt) {
            qr = nil
            hint = "正在获取二维码…"
            struct Login:Decodable { var img:Data?;var code:Int? }
            do {
                let data = try await Embedded.shared.call("qr")
                try Task.checkCancellation()
                guard let image = try JSONDecoder().decode(Login.self,from:data).img.flatMap(NSImage.init(data:)) else { throw Problem("二维码不可用") }
                qr = image
                hint = "请使用网易云音乐 App 扫码"
                for _ in 0..<60 {
                    try await Task.sleep(nanoseconds:2_000_000_000)
                    let data = try await Embedded.shared.call("poll")
                    try Task.checkCancellation()
                    switch try JSONDecoder().decode(Login.self,from:data).code {
                    case 801: continue
                    case 802: hint = "请在手机上确认"
                    case 803:
                        player.signedIn = true
                        dismiss()
                        if player.current.platform == "wy" && !player.playing { player.play(player.current) }
                        return
                    case 800: qr = nil;hint = "二维码已过期，请刷新";return
                    default: throw Problem("登录请求失败")
                    }
                }
                qr = nil;hint = "二维码已过期，请刷新"
            } catch { if !Task.isCancelled { qr = nil;hint = "扫码服务暂不可用，请刷新或稍后重试" } }
        }.onDisappear { Task { _ = try? await Embedded.shared.call("cancel") } }
    }
}
