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
    @Published var scripts = [String:String]()
    var source:String { scripts[sourceName] ?? "" }
    @Published var catalog:Catalog = .full
    @Published var history = [Track]()
    @Published var picks = [Track]()
    @Published var reason = ""
    @Published var refreshing = false
    @Published var showLyrics = false
    @Published var verses = Verse.builtIn(Track.demos[0])
    @Published var lyricStatus = "原创配文 · 纯音乐"
    @Published var offset = 0.0
    @Published var autoLyrics = UserDefaults.standard.bool(forKey:"autoLyrics") {
        didSet { UserDefaults.standard.set(autoLyrics,forKey:"autoLyrics") }
    }
    var hidden = Set(UserDefaults.standard.stringArray(forKey:"hidden") ?? [])
    var lyricTask:Task<Void,Never>?
    var mixID = UUID()
    var recorded = false
    var playedSeconds = 0.0
    var lastTime = 0.0
    var imported = [String:[Verse]]()
    var activeVerse:Int? { verses.lastIndex{$0.time <= progress+offset} }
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
        history = read("history")
        if let name = UserDefaults.standard.string(forKey:"catalogV3"),let saved = Catalog(rawValue:name),saved != .lx { catalog = saved }
        if catalog == .full || catalog == .instrumental {
            current = fullTracks[0]; queue = fullTracks
            loadLyrics()
            if catalog == .full {
                let initial = generation
                Task {
                    guard let songs = try? await audius(""),!songs.isEmpty,initial == generation,catalog == .full,queue == fullTracks,tab == "正在播放" else { return }
                    queue = songs;current = songs[0];loadLyrics()
                }
            }
        }
        observer = audio.addPeriodicTimeObserver(forInterval:CMTime(seconds:0.25,preferredTimescale:600),queue:.main) { [weak self] t in
            Task { @MainActor in
                guard let self else { return }
                if let d = self.audio.currentItem?.duration.seconds,d.isFinite { self.duration = d }
                if t.seconds.isFinite {
                    let dt = t.seconds - self.lastTime
                    if self.playing && dt > 0 && dt < 0.8 { self.playedSeconds += dt }
                    self.lastTime = t.seconds
                    self.progress = max(0,t.seconds)
                    if !self.recorded && self.playedSeconds >= 5 {
                        self.recorded = true
                        self.history.insert(self.current,at:0)
                        self.history = Array(self.history.prefix(80))
                        self.save(self.history,"history")
                    }
                }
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
        if hearts.contains(where:{$0.id == track.id}) {
            hidden.remove(track.fingerprint)
            UserDefaults.standard.set(Array(hidden),forKey:"hidden")
        }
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
            let name = code.components(separatedBy:.newlines).prefix(15).first{ $0.contains("@name ") }?.components(separatedBy:"@name ").last?.trimmingCharacters(in:.whitespaces)
            var label = String((name ?? first.lastPathComponent).prefix(48))
            if label.isEmpty { label = first.lastPathComponent }
            let base = label
            var n = 1
            while let old = scripts[label],old != code { n += 1;label = base+" (\(n))" }
            scripts[label] = code
            sourceName = label
            select(.lx)
        } else {
            for url in panel.urls where !library.contains(where:{$0.url == url}) {
                let parts = url.deletingPathExtension().lastPathComponent.components(separatedBy:" - ")
                library.append(Track(id:url.absoluteString,title:parts.dropFirst().isEmpty ? parts[0] : parts.dropFirst().joined(separator:" - "),artist:parts.count > 1 ? parts[0] : "本地音乐",url:url,theme:library.count%3,kind:"本地"))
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
        guard !q.isEmpty || [.full,.instrumental,.radio].contains(catalog) else { return }
        let id = requestID, selected = catalog
        searching = true
        Task {
            defer { if requestID == id { searching = false } }
            do {
                let list = try await search(q,catalog:selected)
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
        recorded = false; playedSeconds = 0; lastTime = 0
        current = track
        loadLyrics()
        progress = 0; duration = 0; playing = false; message = ""; loading = true
        let id = UUID(), code = source, cached = generated[track.id]
        generation = id
        Task {
            defer { if id == generation { loading = false } }
            do {
                let url:URL
                if let existing = track.url ?? cached { url = existing }
                else if track.kind == "LX" {
                    guard catalog == .lx && !code.isEmpty else { throw Problem("请先在音源管理中导入 LX 脚本") }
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

extension Player {
    func select(_ choice:Catalog) {
        guard choice != .lx || !scripts.isEmpty else { pick(script:true);return }
        mixID = UUID(); refreshing = false
        catalog = choice
        UserDefaults.standard.set(choice.rawValue,forKey:"catalogV3")
        resetSearch()
        if choice == .radio || choice == .instrumental { query = ""; find() }
        else if choice == .full && tab != "为你推荐" { find() }
        else if tab == "搜索" && !query.isEmpty { find() }
        else if tab == "为你推荐" { recommend() }
    }
    func hide(_ song:Track) {
        hidden.insert(song.fingerprint)
        UserDefaults.standard.set(Array(hidden),forKey:"hidden")
        picks.removeAll{$0.fingerprint == song.fingerprint}
    }
    func recommend() {
        let taste = Taste(hearts,history)
        let available = (hearts+history).filter { $0.preview || $0.kind == "LX" }
        let artists = Set(available.map(\.artist).filter{!$0.isEmpty}).shuffled().sorted { taste.scores[$0,default:0] > taste.scores[$1,default:0] }
        let seeds = artists.isEmpty ? ["陈奕迅","Taylor Swift","林俊杰","Adele","Coldplay","王菲"].shuffled().prefix(2) : artists.prefix(2)
        let id = UUID(), selected = catalog
        mixID = id
        let local = (library+Track.demos).shuffled()
        if selected == .instrumental {
            picks = taste.rank(fullTracks.shuffled(),hidden:hidden)
            reason = "全曲 · Kevin MacLeod"
            refreshing = false
            return
        }
        if selected == .full {
            let artists = Set((hearts+history).filter{$0.id.hasPrefix("au:")}.map(\.artist))
                .sorted { taste.scores[$0,default:0] > taste.scores[$1,default:0] }
            let seed = artists.first
            reason = seed.map { "全曲 · 根据你听过的 "+$0 } ?? "全曲 · Audius 热门独立音乐"
            refreshing = true
            picks = []
            Task {
                async let trends = audius("")
                let matches = seed == nil ? [] : (try? await audius(seed!)) ?? []
                let popular = (try? await trends) ?? []
                guard id == mixID else { return }
                refreshing = false
                let pool = matches.shuffled()+popular.shuffled()
                if pool.isEmpty { reason = "Audius 暂无结果，已改用 Kevin MacLeod 全曲" }
                picks = taste.rank((pool.isEmpty ? fullTracks : pool)+library,hidden:hidden)
            }
            return
        }
        if selected == .radio {
            picks = taste.rank(stations.shuffled(),hidden:hidden)
            reason = "根据收藏和收听记录排列直播频道"
            refreshing = false
            return
        }
        reason = (artists.isEmpty ? "探索新歌 · " : "根据收藏和最近收听 · ")+seeds.joined(separator:"、")
        picks = taste.rank(local,hidden:hidden)
        refreshing = true
        Task {
            var songs = [Track]()
            await withTaskGroup(of:[Track].self) { group in
                for artist in seeds {
                    group.addTask { (try? await search(artist,catalog:selected)) ?? [] }
                }
                for await rows in group { songs += rows }
            }
            guard id == mixID else { return }
            refreshing = false
            if songs.isEmpty { reason = "在线曲库暂无结果，已按偏好排列本地曲目" }
            picks = taste.rank(songs.shuffled()+local,hidden:hidden)
        }
    }
    func loadLyrics(force:Bool = false) {
        lyricTask?.cancel()
        let song = current
        offset = UserDefaults.standard.double(forKey:"sync."+song.id)
        verses = []
        if song.kind == "直播" { lyricStatus = "直播电台暂无同步歌词";return }
        if !force {
            if let lines = imported[song.id] { verses = lines;lyricStatus = "已导入 LRC";return }
            if song.kind == "原创" { verses = Verse.builtIn(song); lyricStatus = "原创配文 · 纯音乐";return }
            if let url = song.url,url.isFileURL,
               let raw = try? String(contentsOf:url.deletingPathExtension().appendingPathExtension("lrc"),encoding:.utf8) {
                verses = Verse.parse(raw)
                if !verses.isEmpty { lyricStatus = "同名 LRC";return }
            }
            if !autoLyrics || song.kind == "本地" { lyricStatus = "可导入 LRC 或联网匹配";return }
        }
        lyricStatus = "正在匹配…"
        lyricTask = Task {
            do {
                let lines = try await fetchLyrics(song)
                guard !Task.isCancelled else { return }
                verses = lines
                lyricStatus = "LRCLIB · 自动匹配"
            } catch {
                if !Task.isCancelled { lyricStatus = "暂无同步歌词，可导入 LRC" }
            }
        }
    }
    func importLyrics() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension:"lrc") ?? .plainText]
        guard panel.runModal() == .OK,let url = panel.url else { return }
        let lines = Verse.parse((try? String(contentsOf:url,encoding:.utf8)) ?? "")
        guard !lines.isEmpty else { message = "未找到时间标签，请选择 UTF-8 编码的 LRC 文件";return }
        imported[current.id] = lines
        sync(0)
        loadLyrics()
    }
    func sync(_ value:Double) {
        offset = value
        UserDefaults.standard.set(value,forKey:"sync."+current.id)
    }
    func seek(_ value:Double) {
        guard duration > 0 else { return }
        progress = min(duration,max(0,value))
        audio.seek(to:CMTime(seconds:progress,preferredTimescale:600))
    }
}
