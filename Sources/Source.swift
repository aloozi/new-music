import Foundation
import JavaScriptCore

struct Problem: LocalizedError {
    var errorDescription:String?
    init(_ message:String){ errorDescription = message }
}
struct Job: Codable {
    var code:String
    var track:Track
}
func runSource() {
    guard let job = try? JSONDecoder().decode(Job.self,from:FileHandle.standardInput.readDataToEndOfFile()),
          let js = JSContext() else { exit(1) }
    var result:String?
    let finish:@convention(block) (String)->Void = { result = $0 }
    let request:@convention(block) (String,String,JSValue)->Void = { address,options,callback in
        guard let url = URL(string:address),url.scheme == "https",url.host != nil else {
            callback.call(withArguments:["仅支持 HTTPS"]); return
        }
        let opts = (try? JSONSerialization.jsonObject(with:Data(options.utf8))) as? [String:Any] ?? [:]
        var req = URLRequest(url:url,timeoutInterval:8)
        req.httpMethod = opts["method"] as? String ?? "GET"
        req.allHTTPHeaderFields = opts["headers"] as? [String:String]
        if let body = opts["body"] as? String { req.httpBody = Data(body.utf8) }
        else if let body = opts["body"],JSONSerialization.isValidJSONObject(body) {
            req.httpBody = try? JSONSerialization.data(withJSONObject:body)
        }
        let session = URLSession(configuration:.ephemeral)
        session.dataTask(with:req) { data,response,error in
            DispatchQueue.main.async {
                if let error { callback.call(withArguments:[error.localizedDescription]); return }
                let http = response as? HTTPURLResponse
                callback.call(withArguments:[NSNull(),http?.statusCode ?? 0,String(decoding:data ?? Data(),as:UTF8.self),http?.allHeaderFields ?? [:]])
            }
        }.resume()
        session.finishTasksAndInvalidate()
    }
    js.setObject(finish,forKeyedSubscript:"finish" as NSString)
    js.setObject(request,forKeyedSubscript:"http" as NSString)
    js.setObject(["songmid":String(job.track.id.dropFirst(3)),"name":job.track.title,"singer":job.track.artist,"source":"wy"],forKeyedSubscript:"song" as NSString)
    js.exceptionHandler = { _,_ in result = "error" }
    js.evaluateScript("""
    globalThis.window=globalThis;
    globalThis.console={log(){},warn(){},error(){}};
    let handler, config, started=false;
    function start(){
      if(!handler || !config || started)return;
      started=true;
      const source=config.sources?.wy;
      if(!source) return finish('unsupported');
      const quality=source.qualitys || [];
      const type=quality.includes('128k')?'128k':quality[0]||'128k';
      Promise.resolve().then(()=>handler({source:'wy',action:'musicUrl',info:{type,musicInfo:song}}))
        .then(x=>finish(String(x?.url||x))).catch(()=>finish('error'));
    }
    globalThis.lx={
      env:'desktop',version:'2.9.0',EVENT_NAMES:{request:'request',inited:'inited',updateAlert:'updateAlert'},
      on(event,fn){if(event==='request'){handler=fn;start()}return Promise.resolve()},
      send(event,value){if(event==='inited'){config=value;start()}return Promise.resolve()},
      request(url,options,cb){
        let cancelled=false;
        http(url,JSON.stringify(options||{}),(err,statusCode,raw,headers)=>{
          if(cancelled)return;
          if(err)return cb(new Error(err));
          let body=raw;try{body=JSON.parse(raw)}catch{}
          cb(null,{statusCode,body,headers},body);
        });
        return ()=>{cancelled=true};
      }
    };
    """)
    js.evaluateScript(job.code)
    let end = Date().addingTimeInterval(12)
    while result == nil && Date() < end { RunLoop.current.run(until:Date().addingTimeInterval(0.03)) }
    print(result ?? "timeout")
}
func resolve(_ job:Job) throws -> URL {
    let child = Process(), input = Pipe(), output = Pipe()
    child.executableURL = Bundle.main.executableURL
    child.arguments = ["--source"]
    child.standardInput = input
    child.standardOutput = output
    try child.run()
    let timer = DispatchWorkItem { if child.isRunning { child.terminate() } }
    DispatchQueue.global().asyncAfter(deadline:.now()+15,execute:timer)
    defer { timer.cancel() }
    try input.fileHandleForWriting.write(contentsOf:JSONEncoder().encode(job))
    try input.fileHandleForWriting.close()
    let answer = String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
    guard let url = URL(string:answer),url.scheme == "https",url.host != nil else {
        throw Problem(answer == "unsupported" ? "音源未提供网易云接口" : "音源解析失败，请检查脚本兼容性和网络")
    }
    return url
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
    let lx = catalog == .lx
    var parts = URLComponents(string:lx ? "https://music.163.com/api/search/get/web" : "https://itunes.apple.com/search")!
    let params = lx ? ["s":query,"type":"1","limit":"30","offset":"0"] : ["term":query,"country":catalog.country,"media":"music","entity":"song","limit":"30"]
    parts.queryItems = params.map { URLQueryItem(name:$0.key,value:$0.value) }
    var req = URLRequest(url:parts.url!,timeoutInterval:12)
    if lx { req.setValue("https://music.163.com/",forHTTPHeaderField:"Referer") }
    let (data,resp) = try await URLSession.shared.data(for:req)
    guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("搜索服务暂不可用") }
    typealias Obj = [String:Any]
    let obj = try JSONSerialization.jsonObject(with:data) as? Obj
    if lx {
        let songs = (obj?["result"] as? Obj)?["songs"] as? [Obj] ?? []
        return songs.compactMap { row in
            guard let id = row["id"] as? Int,let name = row["name"] as? String else { return nil }
            let artist = (row["artists"] as? [Obj])?.compactMap{$0["name"] as? String}.joined(separator:" / ")
            return Track(id:"wy:\(id)",title:name,artist:artist ?? "",kind:"LX")
        }
    }
    return (obj?["results"] as? [Obj] ?? []).compactMap { row in
        guard let id = row["trackId"] as? Int,let name = row["trackName"] as? String,
              let s = row["previewUrl"] as? String,let url = URL(string:s),url.scheme == "https" else { return nil }
        let pic = (row["artworkUrl100"] as? String)?.replacingOccurrences(of:"100x100",with:"600x600")
        return Track(id:"am:\(id)",title:name,artist:row["artistName"] as? String ?? "",url:url,image:pic.flatMap(URL.init(string:)),kind:"Apple "+catalog.country+" 试听")
    }
}

enum Catalog:String, CaseIterable, Identifiable {
    case full = "全曲 · Audius", instrumental = "全曲 · 纯音乐"
    case us = "Apple · 美国", hk = "Apple · 香港", jp = "Apple · 日本"
    case deezer = "Deezer", radio = "SomaFM 电台", lx = "网易云 · LX"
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
        case .lx: return "使用已导入的 wy 脚本"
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
