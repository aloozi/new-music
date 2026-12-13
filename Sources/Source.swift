import Foundation


struct Problem: LocalizedError {
    var errorDescription:String?
    init(_ message:String){ errorDescription = message }
}
func search(_ query:String,catalog:Catalog) async throws -> [Track] {
    if catalog == .full { return try await audius(query) }
    if catalog == .instrumental {
        return fullTracks.filter { query.isEmpty || ($0.title+$0.artist).localizedCaseInsensitiveContains(query) }
    }
    if catalog == .radio {
        return stations.filter { query.isEmpty || ($0.title+$0.artist).localizedCaseInsensitiveContains(query) }
    }
    if catalog == .deezer {
        var parts = URLComponents(string:"https://api.deezer.com/search")!
        parts.queryItems = [URLQueryItem(name:"q",value:query),URLQueryItem(name:"limit",value:"30")]
        let (data,_) = try await URLSession.shared.data(for:URLRequest(url:parts.url!,timeoutInterval:12))
        return try deezerTracks(data)
    }
    if catalog == .lx { return try await NetEase.current.songs(query) }
    if let platform = catalog.lxPlatform { return try await domestic(query,platform) }
    if catalog == .all {
        var pool = [Track]()
        await withTaskGroup(of:[Track].self) { group in
            for item in Catalog.aggregate { group.addTask { (try? await search(query,catalog:item)) ?? [] } }
            for await rows in group { pool += rows }
        }
        return ranked(pool,query:query)
    }
    var parts = URLComponents(string:"https://itunes.apple.com/search")!
    let params = ["term":query,"country":catalog.country,"media":"music","entity":"song","limit":"50"]
    parts.queryItems = params.map { URLQueryItem(name:$0.key,value:$0.value) }
    let req = URLRequest(url:parts.url!,timeoutInterval:12)
    let (data,resp) = try await URLSession.shared.data(for:req)
    guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("搜索服务暂不可用") }
    typealias Obj = [String:Any]
    let obj = try JSONSerialization.jsonObject(with:data) as? Obj
    return (obj?["results"] as? [Obj] ?? []).compactMap { row in
        guard let id = row["trackId"] as? Int,let name = row["trackName"] as? String,
              let s = row["previewUrl"] as? String,let url = URL(string:s),url.scheme == "https" else { return nil }
        let pic = (row["artworkUrl100"] as? String)?.replacingOccurrences(of:"100x100",with:"600x600")
        return Track(id:"am:\(id)",title:name,artist:row["artistName"] as? String ?? "",url:url,image:pic.flatMap(URL.init(string:)),kind:"Apple "+catalog.country+" 试听")
    }
}

enum Catalog:String, CaseIterable, Identifiable {
    case all = "聚合搜索", qq = "QQ 音乐", kugou = "酷狗", kuwo = "酷我"
    case full = "全曲 · Audius", instrumental = "全曲 · 纯音乐"
    case us = "Apple · 美国", hk = "Apple · 香港", jp = "Apple · 日本"
    case deezer = "Deezer", radio = "SomaFM 电台", lx = "网易云"
    var id:String { rawValue }
    var country:String { self == .hk ? "HK" : self == .jp ? "JP" : "US" }
    var detail:String {
        switch self {
        case .full: return "可搜索公开播放的独立音乐"
        case .instrumental: return "Kevin MacLeod · 10 首作品"
        case .us: return "欧美及国际曲库 · 试听"
        case .hk: return "华语与粤语 · 试听"
        case .jp: return "日语与动漫 · 试听"
        case .deezer: return "独立曲库 · 试听"
        case .radio: return "连续直播 · 无需脚本"
        case .all: return "并行搜索 8 个曲库 · 含试听"
        case .lx: return "网易云 API · 歌曲、播放与歌词"
        case .qq,.kugou,.kuwo: return "本地匹配 · 公开音频 · 官方页面"
        }
    }
}
let stations:[Track] = [
    ("groovesalad","Groove Salad","氛围电子"),
    ("gsclassic","Groove Salad Classic","经典氛围"),
    ("secretagent","Secret Agent","电影配乐"),
    ("dronezone","Drone Zone","深度放松"),
    ("indiepop","Indie Pop Rocks!","独立流行"),
    ("deepspaceone","Deep Space One","太空音乐")
].enumerated().map { i,entry in
    Track(id:"radio:"+entry.0,title:entry.1,artist:"SomaFM · "+entry.2,url:URL(string:"https://ice5.somafm.com/"+entry.0+"-128-mp3"),theme:i%3,kind:"直播")
}
func deezerTracks(_ data:Data) throws -> [Track] {
    struct Response:Decodable {
        struct Item:Decodable {
            struct Artist:Decodable { var name:String }
            struct Album:Decodable { var cover_big:String? }
            var id:Int
            var title:String
            var artist:Artist
            var album:Album?
            var preview:String?
        }
        var data:[Item]
    }
    return try JSONDecoder().decode(Response.self,from:data).data.compactMap { song in
        guard let s = song.preview,let url = URL(string:s),url.scheme == "https" else { return nil }
        return Track(id:"dz:\(song.id)",title:song.title,artist:song.artist.name,url:url,image:song.album?.cover_big.flatMap(URL.init(string:)),kind:"Deezer 试听")
    }
}
