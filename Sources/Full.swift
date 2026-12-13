import Foundation

let fullTracks:[Track] = [
    "Carefree","Monkeys Spinning Monkeys","Sneaky Snitch","Local Forecast","Wallpaper",
    "Fluffing a Duck","Cipher","Scheming Weasel (faster version)","The Builder","Life of Riley"
].enumerated().map { i,title in
    let root = URL(string:"https://incompetech.com/music/royalty-free/mp3-royaltyfree/")!
    return Track(id:"km:"+title,title:title,artist:"Kevin MacLeod",url:root.appendingPathComponent(title+".mp3"),theme:i%3,kind:"全曲 · 纯音乐")
}

func audiusRows(_ data:Data) throws -> [Track] {
    typealias Object = [String:Any]
    let obj = try JSONSerialization.jsonObject(with:data) as? Object
    guard let rows = obj?["data"] as? [Object] else { throw Problem("Audius 曲库暂不可用") }
    return rows.compactMap { row in
        guard let id = row["id"] as? String, !id.isEmpty, id.allSatisfy({ $0.isLetter || $0.isNumber }),
              let title = row["title"] as? String,
              let artist = (row["user"] as? Object)?["name"] as? String,
              let length = row["duration"] as? Int, length >= 60,
              row["is_streamable"] as? Bool == true,
              row["is_stream_gated"] as? Bool != true,
              row["is_unlisted"] as? Bool != true,
              row["is_delete"] as? Bool != true,
              (row["access"] as? Object)?["stream"] as? Bool != false,
              let url = URL(string:"https://api.audius.co/v1/tracks/\(id)/stream?app_name=TideMusic") else { return nil }
        let cover = (row["artwork"] as? Object)?["480x480"] as? String
        return Track(id:"au:"+id,title:title,artist:artist,url:url,image:cover.flatMap(URL.init(string:)),kind:"全曲 · "+String(format:"%d:%02d",length/60,length%60))
    }
}
func audius(_ query:String) async throws -> [Track] {
    let route = query.isEmpty ? "trending" : "search"
    var parts = URLComponents(string:"https://api.audius.co/v1/tracks/"+route)!
    var params = ["app_name":"TideMusic","limit":"40"]
    if !query.isEmpty { params["query"] = query }
    parts.queryItems = params.map { URLQueryItem(name:$0.key,value:$0.value) }
    let (data,response) = try await URLSession.shared.data(for:URLRequest(url:parts.url!,timeoutInterval:12))
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard status == 200 else { throw Problem("Audius 服务返回 \(status)，可切换到「全曲 · 纯音乐」") }
    return try audiusRows(data)
}
