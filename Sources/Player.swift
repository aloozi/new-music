import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

@MainActor final class Player: ObservableObject {
    @Published var current = Track.demos[0]
    @Published var queue = Track.demos
    @Published var library = [Track]()
    @Published var hearts = [Track]()
    @Published var results = [Track]()
    @Published var tab = "正在播放"
    @Published var query = ""
    @Published var playing = false
    @Published var progress = 0.0
    @Published var duration = 0.0
    @Published var volume = 0.65 { didSet { audio.volume = Float(volume) } }
    @Published var mode = 0
    @Published var message = ""
    @Published var source = ""
    @Published var sourceName = ""
    @Published var loading = false
    @Published var searching = false
    let audio = AVPlayer()
    var observer:Any?
    var end:Any?
    var generation = UUID()
    var requestID = UUID()
    var generated = [String:URL]()
    init() {
        audio.volume = Float(volume)
        library = read("library")
        hearts = read("hearts")
        observer = audio.addPeriodicTimeObserver(forInterval:CMTime(seconds:0.25,preferredTimescale:600),queue:.main) { [weak self] t in
            Task { @MainActor in
                guard let self else { return }
                if let d = self.audio.currentItem?.duration.seconds,d.isFinite { self.duration = d }
                if t.seconds.isFinite { self.progress = max(0,t.seconds) }
                if self.audio.currentItem?.status == .failed && self.playing {
                    self.message = "无法播放，请检查文件、音源或网络"
                    self.playing = false
                }
            }
        }
    }
    func read(_ key:String)->[Track] {
        (try? JSONDecoder().decode([Track].self,from:UserDefaults.standard.data(forKey:key) ?? Data())) ?? []
    }
    func save(_ list:[Track],_ key:String) { UserDefaults.standard.set(try? JSONEncoder().encode(list),forKey:key) }
    func like(_ track:Track) {
        if hearts.contains(where:{$0.id == track.id}) { hearts.removeAll{$0.id == track.id} }
        else { hearts.insert(track,at:0) }
        save(hearts,"hearts")
    }
    func pick(script:Bool) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = script ? [.javaScript] : [.audio]
        panel.allowsMultipleSelection = !script
        guard panel.runModal() == .OK,let first = panel.url else { return }
        if script {
            let alert = NSAlert()
            alert.messageText = "信任并启用 \(first.lastPathComponent)？"
            alert.informativeText = "脚本可向 HTTPS 地址发送请求，包含所选歌曲信息，也可能访问内网。仅导入你信任的脚本。退出后自动停用。"
            alert.addButton(withTitle:"取消")
            alert.addButton(withTitle:"启用")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            guard let code = try? String(contentsOf:first,encoding:.utf8),!code.isEmpty,code.utf8.count < 3000000 else { message = "请选择 3 MB 以内的 UTF-8 脚本";return }
            source = code
            sourceName = first.lastPathComponent
            resetSearch()
        } else {
            for url in panel.urls where !library.contains(where:{$0.url == url}) {
                library.append(Track(id:url.absoluteString,title:url.deletingPathExtension().lastPathComponent,artist:"本地音乐",url:url,theme:library.count%3,kind:"本地"))
            }
            save(library,"library")
            tab = "本地音乐"
        }
    }
    func resetSearch() {
        results = []; requestID = UUID(); searching = false; message = ""
    }
    func find() {
        resetSearch()
        tab = "搜索"
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let id = requestID, lx = !source.isEmpty
        searching = true
        Task {
            defer { if requestID == id { searching = false } }
            do {
                let list = try await search(q,lx:lx)
                if requestID == id { results = list }
            } catch { if requestID == id { message = error.localizedDescription } }
        }
    }
    func toggle() {
        if playing { audio.pause();playing = false }
        else if audio.currentItem?.status == .readyToPlay { audio.play();playing = true }
        else { play(current) }
    }
    func step(_ delta:Int,auto:Bool = false) {
        guard !queue.isEmpty else { return }
        let i = queue.firstIndex{$0.id == current.id} ?? 0
        let n = queue.count
        let shift = mode == 2 && auto ? 0 : mode == 1 && n>1 ? Int.random(in:1..<n) : delta
        play(queue[(i+n+shift)%n])
    }
    func play(_ track:Track) {
        if let end { NotificationCenter.default.removeObserver(end) }
        audio.pause()
        audio.replaceCurrentItem(with:nil)
        current = track
        progress = 0; duration = 0; playing = false; message = ""; loading = true
        let id = UUID(), code = source, cached = generated[track.id]
        generation = id
        Task {
            defer { if id == generation { loading = false } }
            do {
                let url:URL
                if let existing = track.url ?? cached { url = existing }
                else if track.kind == "LX" {
                    guard !code.isEmpty else { throw Problem("请先在音源管理中导入 LX 脚本") }
                    url = try await Task.detached { try resolve(Job(code:code,track:track)) }.value
                } else {
                    url = try await Task.detached { try track.demoURL() }.value
                    generated[track.id] = url
                }
                guard id == generation else { return }
                if url.isFileURL && !FileManager.default.fileExists(atPath:url.path) { throw Problem("本地文件已移动或删除") }
                let item = AVPlayerItem(url:url)
                end = NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:item,queue:.main) { [weak self] _ in
                    Task { @MainActor in if self?.generation == id { self?.step(1,auto:true) } }
                }
                audio.replaceCurrentItem(with:item)
                audio.play();playing = true
            } catch { if id == generation { message = error.localizedDescription } }
        }
    }
}
