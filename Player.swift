import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct Song: Codable, Identifiable {
  var id: String
  var title: String
  var artist: String
  var art: String = "0"
  var source: String = "原创"
  var url: URL? {
    if source == "原创" { return Bundle.main.url(forResource: art, withExtension: "wav") }
    return URL(string: id)
  }
}

@MainActor final class Player: ObservableObject {
  static let demos = ["落日航线", "绯色回声", "深林微光"].enumerated().map {
    Song(id: "demo\($0.offset)", title: $0.element, artist: "Ripple Studio", art: String($0.offset))
  }
  @Published var songs = demos
  @Published var active = demos[0]
  @Published var queue = demos
  @Published var results = [Song]()
  @Published var likes = Set<String>()
  @Published var recent = [Song]()
  @Published var page = 0
  @Published var playing = false
  @Published var mode = 0
  @Published var time = 0.0
  @Published var duration = 0.0
  @Published var volume: Float = 0.55 { didSet { audio.volume = volume } }
  @Published var message = ""
  @Published var searching = false
  @Published var script = ""
  let audio = AVPlayer()
  var token: NSObjectProtocol?
  var clock: Any?
  var request = UUID()
  var lookup = UUID()
  var resolver: Source?
  let defaults = UserDefaults.standard
  init() {
    if let data = defaults.data(forKey: "library"),
      let saved = try? JSONDecoder().decode([Song].self, from: data)
    {
      songs = saved
    }
    likes = Set(defaults.stringArray(forKey: "likes") ?? [])
    recent = (defaults.stringArray(forKey: "history") ?? []).compactMap { id in
      songs.first { $0.id == id }
    }
    queue = songs
    active = recent.first ?? songs[0]
    audio.volume = volume
    clock = audio.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main
    ) { [weak self] t in
      MainActor.assumeIsolated {
        guard let self, let item = self.audio.currentItem else { return }
        if item.status == .failed {
          self.fail()
          return
        }
        if t.seconds.isFinite { self.time = t.seconds }
        if item.duration.seconds.isFinite { self.duration = item.duration.seconds }
      }
    }
  }
  func save() {
    defaults.set(try? JSONEncoder().encode(songs), forKey: "library")
    defaults.set(Array(likes), forKey: "likes")
    defaults.set(recent.map(\.id), forKey: "history")
  }
  func add(_ song: Song) {
    if !songs.contains(where: { $0.id == song.id }) { songs.append(song) }
  }
  func like(_ song: Song) {
    add(song)
    if !likes.insert(song.id).inserted { likes.remove(song.id) }
    save()
  }
  func fail() {
    audio.pause()
    playing = false
    message = "播放失败，请检查文件、网络或切换音源"
  }
  func play(_ song: Song, _ list: [Song]) {
    request = UUID()
    let key = request
    resolver = nil
    audio.replaceCurrentItem(with: nil)
    active = song
    queue = list.isEmpty ? [song] : list
    time = 0
    duration = 0
    playing = false
    message = ""
    if song.source == "LX" {
      guard !script.isEmpty else {
        message = "请在音源中载入 LX 脚本"
        return
      }
      message = "正在解析音源…"
      resolver = Source()
      resolver?.resolve(script, song) { [weak self] url in
        guard let self, key == request else { return }
        resolver = nil
        guard let url else {
          fail()
          return
        }
        start(url)
      }
    } else if let url = song.url {
      start(url)
    } else {
      fail()
    }
  }
  func start(_ url: URL) {
    message = ""
    let item = AVPlayerItem(url: url)
    audio.replaceCurrentItem(with: item)
    if let token { NotificationCenter.default.removeObserver(token) }
    token = NotificationCenter.default.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.skip(1, ended: true) }
    }
    add(active)
    recent.removeAll { $0.id == active.id }
    recent.insert(active, at: 0)
    recent = Array(recent.prefix(100))
    save()
    playing = true
    audio.play()
    let key = request
    Task {
      try? await Task.sleep(for: .seconds(12))
      if key == request && playing && audio.timeControlStatus != .playing && time == 0 { fail() }
    }
  }
  func toggle() {
    if playing {
      audio.pause()
      playing = false
    } else if audio.currentItem == nil || audio.currentItem?.status == .failed || !message.isEmpty {
      play(active, queue)
    } else {
      audio.play()
      playing = true
    }
  }
  func skip(_ delta: Int, ended: Bool = false) {
    let n = queue.count
    guard n > 0 else { return }
    let i = queue.firstIndex { $0.id == active.id } ?? 0
    let step = ended && mode == 1 ? 0 : (mode == 2 && n > 1 ? Int.random(in: 1..<n) : delta)
    play(queue[(i + step + n) % n], queue)
  }
  func files() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.audio]
    panel.allowsMultipleSelection = true
    guard panel.runModal() == .OK else { return }
    let items = panel.urls.map {
      Song(
        id: $0.absoluteString, title: $0.deletingPathExtension().lastPathComponent, artist: "本地音乐",
        source: "本地")
    }
    items.forEach(add)
    if let first = items.first {
      play(first, items)
      page = 1
    }
  }
  func search(_ word: String, lx: Bool) async {
    let key = UUID()
    lookup = key
    page = 5
    results = []
    searching = true
    message = ""
    defer { if lookup == key { searching = false } }
    var parts = URLComponents(
      string: lx ? "https://music.163.com/api/search/get/web" : "https://itunes.apple.com/search")!
    parts.queryItems = [
      URLQueryItem(name: lx ? "s" : "term", value: word), URLQueryItem(name: "limit", value: "30"),
    ]
    parts.queryItems! +=
      lx
      ? [.init(name: "type", value: "1")]
      : [.init(name: "entity", value: "song"), .init(name: "country", value: "CN")]
    do {
      var req = URLRequest(url: parts.url!, timeoutInterval: 12)
      if lx { req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer") }
      let (data, _) = try await URLSession.shared.data(for: req)
      guard key == lookup else { return }
      let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
      let rows =
        (lx ? (json?["result"] as? [String: Any])?["songs"] : json?["results"]) as? [[String: Any]]
      results = (rows ?? []).compactMap { r -> Song? in
        if lx, let id = r["id"] as? Int, let name = r["name"] as? String {
          let artist = (r["artists"] as? [[String: Any]])?.first?["name"] as? String ?? ""
          return Song(id: String(id), title: name, artist: artist, source: "LX")
        }
        guard let u = r["previewUrl"] as? String, u.hasPrefix("https://") else { return nil }
        let art = (r["artworkUrl100"] as? String)?.replacingOccurrences(
          of: "100x100", with: "600x600")
        return Song(
          id: u, title: r["trackName"] as? String ?? word, artist: r["artistName"] as? String ?? "",
          art: art ?? "1", source: "试听")
      }
      var seen = Set<String>()
      results = results.filter { seen.insert($0.id).inserted }
      if results.isEmpty { message = "没有可用结果，请换个关键词或音源" }
    } catch { if key == lookup { message = "搜索失败，请检查网络或切换音源" } }
  }
}
