import Foundation

struct NetEase {
    var port:Int?
    static var current:NetEase {
        let n = UserDefaults.standard.integer(forKey:"neteasePort")
        return NetEase(port:(1...65535).contains(n) ? n : nil)
    }

    func request(_ route:String,_ args:[String:String],_ path:String,_ form:[String:String]) -> URLRequest {
        let local = port != nil
        let base = port.map{"http://127.0.0.1:"+String($0)+route} ?? "https://music.163.com/api/"+path
        var parts = URLComponents(string:base)!
        parts.queryItems = (local ? args : form).map{URLQueryItem(name:$0.key,value:$0.value)}
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        var req = URLRequest(url:local ? parts.url! : URL(string:base)!,timeoutInterval:6)
        if local { req.httpShouldHandleCookies = false }
        else {
            req.httpMethod = "POST"
            req.httpBody = Data((parts.percentEncodedQuery ?? "").utf8)
            req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
            req.setValue("https://music.163.com/",forHTTPHeaderField:"Referer")
        }
        return req
    }
    func fetch(_ req:URLRequest) async throws -> Data {
        if port == nil,let url = req.url,let body = req.httpBody {
            let paths = ["/api/cloudsearch/pc":"/cloudsearch","/api/search/get":"/search","/api/song/lyric":"/lyric","/api/song/enhance/player/url/v1":"/song/url/v1","/api/song/enhance/player/url":"/song/url"]
            var fields = URLComponents()
            fields.percentEncodedQuery = String(decoding:body,as:UTF8.self)
            var params = [String:String]()
            for item in fields.queryItems ?? [] { params[item.name] = item.value }
            let args = ["keywords":params["s"] ?? "","id":params["id"] ?? params["ids"]?.trimmingCharacters(in:CharacterSet(charactersIn:"[]")) ?? ""]
            if let route = paths[url.path],let data = try? await Embedded.shared.call(route,args),
               let object = try? JSONSerialization.jsonObject(with:data) as? [String:Any],object["code"] as? Int == 200 {
                return data
            }
        }
        try Task.checkCancellation()
        let (data,response) = try await URLSession.shared.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("网易云接口暂不可用") }
        return data
    }
    func songs(_ query:String) async throws -> [Track] {
        let args = ["keywords":query,"type":"1","offset":"0","limit":"50"]
        var form = ["s":query,"type":"1","offset":"0","limit":"50","total":"true"]
        for cloud in [true,false] {
            try Task.checkCancellation()
            if !cloud { form.removeValue(forKey:"total") }
            let req = request(cloud ? "/cloudsearch" : "/search",args,cloud ? "cloudsearch/pc" : "search/get",form)
            if let data = try? await fetch(req),let list = try? domesticRows(data,"wy"), !list.isEmpty { return list }
        }
        if port != nil { throw Problem("请检查本机网易云 API 服务或切回直连") }
        try Task.checkCancellation()
        return try await domestic(query,"wy")
    }

    static func parseLink(_ data:Data,id:Int) throws -> (URL,Bool)? {
        struct Response:Decodable {
            struct Entry:Decodable {
                let id:Int
                let url:String?
                let code:Int?
                let freeTrialInfo:Trial?
                struct Trial:Decodable {}
            }
            let data:[Entry]
        }
        let result = try JSONDecoder().decode(Response.self,from:data)
        guard let row = result.data.first(where:{$0.id == id}),row.code == nil || row.code == 200,
              let raw = row.url,var parts = URLComponents(string:raw),let host = parts.host,
              ["http","https"].contains(parts.scheme ?? ""),parts.user == nil,parts.password == nil else { return nil }
        if parts.scheme == "http" && (host.hasSuffix(".music.126.net") || host.hasSuffix(".music.163.com")) { parts.scheme = "https" }
        guard parts.scheme == "https",let url = parts.url else { return nil }
        return (url,row.freeTrialInfo != nil)
    }

    func link(_ song:Track) async throws -> (URL,Bool)? {
        guard let id = Int(song.id.dropFirst(3)),id > 0 else { return nil }
        let key = String(id)
        let requests = [
            request("/song/url/v1",["id":key,"level":"standard"],"song/enhance/player/url/v1",["ids":"["+key+"]","level":"standard","encodeType":"flac"]),
            request("/song/url",["id":key,"br":"128000"],"song/enhance/player/url",["ids":"["+key+"]","br":"128000"])
        ]
        for req in requests {
            try Task.checkCancellation()
            if let data = try? await fetch(req),let result = try? Self.parseLink(data,id:id) { return result }
        }
        return nil
    }
    func lyrics(_ song:Track) async throws -> [Verse] {
        let key = String(song.id.dropFirst(3))
        let req = request("/lyric",["id":key],"song/lyric",["id":key,"tv":"-1","lv":"-1","kv":"-1","rv":"-1","_nmclfl":"1"])
        struct Result:Decodable { struct LRC:Decodable { let lyric:String };let lrc:LRC }
        let data = try await fetch(req)
        return Verse.parse(try JSONDecoder().decode(Result.self,from:data).lrc.lyric)
    }
}
