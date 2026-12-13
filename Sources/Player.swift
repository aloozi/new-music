import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

@MainActor final class Player: ObservableObject {
    @Published var signedIn = false
    @Published var accountOpen = false
    @Published var serviceStatus = "启动中"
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
    @Published var previewOption:Track?
    var previewLookup:Task<Void,Never>?
    var playbackTask:Task<Void,Never>?
    @Published var catalog:Catalog = .lx
    @Published var searchStatus = ""
    var searchTask:Task<Void,Never>?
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
    @Published var loading = false
    @Published var searching = false
    let audio = AVPlayer()
    var observer:Any?
    var end:Any?
    var generation = UUID()
    var requestID = UUID()
    var generated = [String:URL]()
    init() {
        Task {
            let data = try? await Embedded.shared.call("health")
            serviceStatus = data == nil ? "不可用 · 直连备用" : "已连接"
        }
        audio.volume = Float(volume)
        library = read("library")
        hearts = read("hearts")
        history = read("history")
        if let name = UserDefaults.standard.string(forKey:"catalogV6"),let saved = Catalog(rawValue:name.replacingOccurrences(of:" · LX",with:"")) { catalog = saved }
        if catalog == .all || catalog == .full || catalog == .instrumental {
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
    func pick() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        do {
            for url in panel.urls where !library.contains(where:{$0.url == url}) {
                let parts = url.deletingPathExtension().lastPathComponent.components(separatedBy:" - ")
                library.append(Track(id:url.absoluteString,title:parts.dropFirst().isEmpty ? parts[0] : parts.dropFirst().joined(separator:" - "),artist:parts.count > 1 ? parts[0] : "本地音乐",url:url,theme:library.count%3,kind:"本地"))
            }
            save(library,"library")
            tab = "本地音乐"
        }
    }
    func resetSearch() {
        searchTask?.cancel(); searchStatus = ""
        results = []; requestID = UUID(); searching = false; message = ""
    }
    func find() {
        resetSearch()
        tab = "搜索"
        let q = query.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !q.isEmpty || [.full,.instrumental,.radio].contains(catalog) else { return }
        let id = requestID, selected = catalog
        searching = true
        let targets = selected == .all ? Catalog.aggregate : [selected]
        let local = selected == .all ? library : []
        searchTask = Task {
            defer { if requestID == id { searching = false } }
            var pool = [Catalog:[Track]](), failed = [String]()
            await withTaskGroup(of:(Catalog,[Track]?).self) { group in
                for target in targets {
                    group.addTask { (target,try? await search(q,catalog:target)) }
                }
                for await (target,rows) in group {
                    guard requestID == id,!Task.isCancelled else { group.cancelAll();return }
                    if let rows { pool[target] = rows } else { failed.append(target.rawValue) }
                    let candidates = local + targets.flatMap { pool[$0] ?? [] }
                    let sorted = await Task.detached { ranked(candidates,query:q) }.value
                    guard requestID == id,!Task.isCancelled else { group.cancelAll();return }
                    results = sorted
                    searchStatus = "匹配 "+String(sorted.count)+" 首 · 已响应 "+String(pool.count)+"/"+String(targets.count)
                    if !failed.isEmpty { searchStatus += " · 暂不可用 "+failed.joined(separator:"、") }
                }
            }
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
        playbackTask?.cancel()
        previewLookup?.cancel()
        previewOption = nil
        if let end { NotificationCenter.default.removeObserver(end) }
        audio.pause()
        audio.replaceCurrentItem(with:nil)
        recorded = false; playedSeconds = 0; lastTime = 0
        current = track
        loadLyrics()
        progress = 0; duration = 0; playing = false; message = ""; loading = true
        let id = UUID(), cached = generated[track.id]
        generation = id
        playbackTask = Task {
            defer { if id == generation { loading = false } }
            do {
                let item:AVPlayerItem
                if track.kind == "LX" {
                    item = try await directItem(track)
                } else {
                    let url:URL
                    if let existing = track.url ?? cached { url = existing }
                    else {
                        url = try await Task.detached { try track.demoURL() }.value
                        generated[track.id] = url
                    }
                    if url.isFileURL && !FileManager.default.fileExists(atPath:url.path) { throw Problem("本地文件已移动或删除") }
                    item = AVPlayerItem(url:url)
                }
                guard id == generation else { return }
                end = NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:item,queue:.main) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, self.generation == id else { return }
                        if track.preview && !self.queue.contains(where:{$0.id == track.id}) {
                            self.audio.pause()
                            self.playing = false
                            self.audio.seek(to:.zero)
                        } else { self.step(1,auto:true) }
                    }
                }
                previewLookup?.cancel()
                previewOption = nil
                audio.replaceCurrentItem(with:item)
                audio.play();playing = true
            } catch {
                guard id == generation else { return }
                message = error.localizedDescription

            }
        }
    }
}

extension Player {
    func select(_ choice:Catalog) {

        mixID = UUID(); refreshing = false
        catalog = choice
        UserDefaults.standard.set(choice.rawValue,forKey:"catalogV6")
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
        if selected == .full || selected == .all {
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
            if (!autoLyrics && song.platform != "wy") || song.kind == "本地" { lyricStatus = "可导入 LRC 或联网匹配";return }
        }
        lyricStatus = "正在匹配…"
        lyricTask = Task {
            do {
                let lines = try await (song.platform == "wy" ? NetEase.current.lyrics(song) : fetchLyrics(song))
                guard !lines.isEmpty else { throw Problem("暂无歌词") }
                guard !Task.isCancelled else { return }
                verses = lines
                lyricStatus = song.platform == "wy" ? "网易云 · 同步歌词" : "LRCLIB · 自动匹配"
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
