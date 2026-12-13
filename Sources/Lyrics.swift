import Foundation

struct Verse:Equatable {
    var time:Double
    var text:String
    static func parse(_ raw:String)->[Verse] {
        let pattern = try! NSRegularExpression(pattern:#"\[(\d+):(\d{1,2})(?:[.:](\d{1,3}))?\]"#)
        var offset = 0.0
        var rows = [Verse]()
        for line in raw.components(separatedBy:.newlines) {
            if line.lowercased().hasPrefix("[offset:"),let value = Double(line.dropFirst(8).prefix(while:{$0 != "]"})) {
                offset = value/1000
            }
            let string = line as NSString
            let matches = pattern.matches(in:line,range:NSRange(location:0,length:string.length))
            guard let last = matches.last else { continue }
            let text = string.substring(from:NSMaxRange(last.range)).trimmingCharacters(in:.whitespaces)
            guard !text.isEmpty else { continue }
            for m in matches {
                guard let minutes = Double(string.substring(with:m.range(at:1))),
                      let seconds = Double(string.substring(with:m.range(at:2))),seconds < 60,minutes < 10000 else { continue }
                let frac = m.range(at:3).location == NSNotFound ? "" : string.substring(with:m.range(at:3))
                rows.append(Verse(time:minutes*60+seconds+(Double("0."+frac) ?? 0),text:text))
            }
        }
        return rows.map { Verse(time:max(0,$0.time-offset),text:$0.text) }.sorted{$0.time<$1.time}
    }
    static func builtIn(_ song:Track)->[Verse] {
        let lines = [
            ["落日轻轻沉进海面","晚风吹散了白天","你把余晖装进口袋","等第一颗星出现","远处的灯一盏盏亮","潮水漫过旧台阶","再陪我走一小段吧","走到月光铺满长街"],
            ["汽水在冰块里冒泡","海风有薄荷的味道","沿着浪花奔跑","脚印被潮汐抹掉","听见白帆轻轻摇","云朵停在了树梢","夏天寄来的明信片","写着海岸的坐标"],
            ["关掉城市的灯火","窗外银河缓缓流过","耳机里有一颗星球","绕着你的声音转动","让时间暂时停泊","让重力放开双手","我在蓝色轨道等你","等你向我挥挥手"]
        ]
        return lines[song.theme].enumerated().map { Verse(time:Double($0.offset)*4,text:$0.element) }
    }
}
func fetchLyrics(_ song:Track) async throws -> [Verse] {
    var parts = URLComponents(string:"https://lrclib.net/api/search")!
    parts.queryItems = [URLQueryItem(name:"track_name",value:song.title),URLQueryItem(name:"artist_name",value:song.artist)]
    var req = URLRequest(url:parts.url!,timeoutInterval:10)
    req.setValue("TideMusic/0.2 (https://github.com/aloozi/new-music)",forHTTPHeaderField:"User-Agent")
    let (data,_) = try await URLSession.shared.data(for:req)
    struct Hit:Decodable { var syncedLyrics:String? }
    let hits = try JSONDecoder().decode([Hit].self,from:data)
    for hit in hits {
        let verses = Verse.parse(hit.syncedLyrics ?? "")
        if !verses.isEmpty { return verses }
    }
    throw Problem("未匹配到同步歌词，可导入 LRC")
}
