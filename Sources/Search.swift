import Foundation

extension Track {
    var platform:String { String(id.prefix(2)) }
    var displayKind:String {
        guard kind == "LX" else { return kind }
        if platform == "wy" { return "网易云音乐" }
        return (["wy":"网易云","tx":"QQ 音乐","kg":"酷狗","kw":"酷我"][platform] ?? platform)+" · 自动匹配"
    }
}

func normalized(_ s:String)->String {
    let folded = s.folding(options:[.caseInsensitive,.widthInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US_POSIX"))
    let text = folded.unicodeScalars.contains(where:{$0.value >= 0x3400}) ?
        folded.applyingTransform(StringTransform("Traditional-Simplified"),reverse:false) ?? folded : folded
    return text.filter { $0.isLetter || $0.isNumber }
}

func ranked(_ rows:[Track],query:String)->[Track] {
    let key = normalized(query)
    guard !key.isEmpty else { return rows }
    let words = query.split{ !$0.isLetter && !$0.isNumber }.map{normalized(String($0))}.filter{!$0.isEmpty}
    let variants = ["伴奏","翻唱","纯音乐","混音","现场版","remix","cover","karaoke","instrumental","加速版","降调版","live","dj"]
    var matches = [(Track,Int,String)]()
    for t in rows {
        let title = normalized(t.title), artist = normalized(t.artist)
        let exactPair = title+artist == key || artist+title == key
        let exact = title == key || artist == key || exactPair
        let joined = (title+artist).contains(key) || (artist+title).contains(key)
        guard joined || (!words.isEmpty && words.allSatisfy({title.contains($0) || artist.contains($0)})) else { continue }
        var score = exactPair ? 150 : title == key ? 135 : artist == key ? 120 : joined ? 90 : 80
        if !exact && words.contains(title) { score += 20 }
        if !exact && words.contains(artist) { score += 10 }
        if title != key && variants.contains(where:{title.contains($0) && !key.contains($0)}) { score -= 50 }
        if t.kind == "LX" { score += 5 }
        else if !t.preview { score += 8 }
        // Preserve distinct playback routes, collapse regional preview duplicates.
        let route = t.preview ? "preview" : t.platform
        matches.append((t,score,route+"|"+title+"|"+artist))
    }
    var seen = Set<String>(), ids = Set<String>()
    return matches.sorted{$0.1 > $1.1}.compactMap { t,_,key in
        guard seen.insert(key).inserted,ids.insert(t.id).inserted else { return nil }
        return t
    }
}

extension Catalog {
    static let aggregate:[Catalog] = [.lx,.qq,.kugou,.kuwo,.hk,.us,.deezer,.full]
    var lxPlatform:String? {
        switch self {
        case .lx: return "wy"
        case .qq: return "tx"
        case .kugou: return "kg"
        case .kuwo: return "kw"
        default: return nil
        }
    }
}

func domestic(_ query:String,_ platform:String) async throws -> [Track] {
    let endpoint:String, origin:String, params:[String:String]
    switch platform {
    case "tx":
        endpoint = "https://c.y.qq.com/soso/fcgi-bin/client_search_cp"
        origin = "https://y.qq.com/"
        params = ["w":query,"p":"1","n":"50","format":"json","t":"0","platform":"yqq.json"]
    case "kg":
        endpoint = "https://mobilecdn.kugou.com/api/v3/search/song"
        origin = "https://www.kugou.com/"
        params = ["keyword":query,"page":"1","pagesize":"50","format":"json"]
    case "kw":
        endpoint = "https://search.kuwo.cn/r.s"
        origin = "https://www.kuwo.cn/"
        params = ["all":query,"pn":"0","rn":"50","ft":"music","encoding":"utf8","rformat":"json","mobi":"1"]
    default:
        endpoint = "https://music.163.com/api/search/get/web"
        origin = "https://music.163.com/"
        params = ["s":query,"type":"1","limit":"50","offset":"0"]
    }
    var parts = URLComponents(string:endpoint)!
    parts.queryItems = params.map { URLQueryItem(name:$0.key,value:$0.value) }
    parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
    var req = URLRequest(url:parts.url!,timeoutInterval:8)
    req.setValue(origin,forHTTPHeaderField:"Referer")
    let (data,response) = try await URLSession.shared.data(for:req)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("曲库暂不可用") }
    return try domesticRows(data,platform)
}

func domesticRows(_ data:Data,_ platform:String) throws -> [Track] {
    typealias Obj = [String:Any]
    let root = try JSONSerialization.jsonObject(with:data) as? Obj
    let body = root?["data"] as? Obj
    let raw:Any?
    switch platform {
    case "tx": raw = (body?["song"] as? Obj)?["list"]
    case "kg": raw = body?["info"]
    case "kw": raw = root?["abslist"]
    default: raw = (root?["result"] as? Obj)?["songs"]
    }
    guard let rows = raw as? [Obj] else { throw Problem("曲库未返回歌曲列表") }
    return rows.compactMap { row -> Track? in
        func field(_ keys:String...) -> String {
            for k in keys {
                if let n = row[k] as? NSNumber { return n.stringValue }
                if let s = row[k] as? String,!s.isEmpty {
                    return s.replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression).replacingOccurrences(of:"&amp;",with:"&")
                }
            }
            return ""
        }
        let singers = (row["artists"] ?? row["ar"] ?? row["singer"]) as? [Obj]
        let artist = singers?.compactMap{$0["name"] as? String}.joined(separator:" / ") ?? field("singername","ARTIST")
        let title = field("songname","name","SONGNAME","NAME")
        let hash = field("hash")
        let mid = field("songmid","mid","id","audio_id","MUSICRID").replacingOccurrences(of:"MUSIC_",with:"")
        let id = platform == "kg" ? hash : mid
        guard !id.isEmpty,!title.isEmpty,!artist.isEmpty else { return nil }
        let album = (row["al"] ?? row["album"]) as? Obj
        let pic = (album?["picUrl"] as? String)?.replacingOccurrences(of:"http://",with:"https://")
        var track = Track(id:platform+":"+id,title:title,artist:artist,image:pic.flatMap(URL.init(string:)),kind:"LX")
        track.metadata = ["songmid":mid.isEmpty ? id : mid,"hash":hash,"songId":field("songid","id","audio_id"),
                          "albumId":field("albumid","album_id","ALBUMID"),"albumName":album?["name"] as? String ?? field("albumname","album_name","ALBUM"),
                          "strMediaMid":field("strMediaMid","media_mid","songmid")]
        if let ms = (row["dt"] ?? row["duration"]) as? Int,platform == "wy" { track.metadata?["seconds"] = String(ms/1000) }
        if platform == "tx" { track.metadata?["seconds"] = field("interval") }
        return track
    }
}
