import AVFoundation

extension Track {
    func sameSong(_ other:Track)->Bool {
        !normalized(artist).isEmpty && !normalized(title).isEmpty &&
        normalized(title) == normalized(other.title) && normalized(artist) == normalized(other.artist)
    }
    var official:URL? {
        guard kind == "LX" else { return nil }
        let key = String(id.dropFirst(3))
        guard !key.isEmpty,key.allSatisfy({$0.isLetter || $0.isNumber}) else { return nil }
        let base = ["wy":"https://music.163.com/#/song?id=","tx":"https://y.qq.com/n/ryqq/songDetail/",
                    "kg":"https://www.kugou.com/song/#hash=","kw":"https://www.kuwo.cn/play_detail/"]
        return base[platform].flatMap{URL(string:$0+key)}
    }
    var seconds:Double? { metadata?["seconds"].flatMap(Double.init) }
}
func acceptLength(_ seconds:Double,expected:Double?)->Bool {
    guard seconds.isFinite, seconds > 0 else { return false }
    guard let expected,expected > 0 else { return seconds > 61 }
    return abs(seconds-expected) <= max(6,expected*0.04)
}

func publicURL(_ song:Track) async throws -> URL? {
    if let url = song.url, !song.preview { return url }
    let key = String(song.id.dropFirst(3))
    guard !key.isEmpty,key.allSatisfy({$0.isLetter || $0.isNumber}) else { return nil }
    if song.platform == "tx" {
        // Guest request only. No account, cookies or fallback for restricted responses.
        let param:[String:Any] = ["guid":String(Int.random(in:1000000000...9999999999)),
            "songmid":[key],"songtype":[0],"uin":"0","loginflag":0,"platform":"20"]
        let query:[String:Any] = ["comm":["uin":0,"ct":24,"cv":0,"format":"json"] as [String:Any],
            "req_0":["module":"vkey.GetVkeyServer","method":"CgiGetVkey","param":param] as [String:Any]]
        var parts = URLComponents(string:"https://u.y.qq.com/cgi-bin/musicu.fcg")!
        parts.queryItems = [URLQueryItem(name:"data",value:String(decoding:try JSONSerialization.data(withJSONObject:query),as:UTF8.self))]
        var request = URLRequest(url:parts.url!,timeoutInterval:6)
        request.httpShouldHandleCookies = false
        request.setValue("https://y.qq.com/",forHTTPHeaderField:"Referer")
        let (data,_) = try await URLSession.shared.data(for:request)
        typealias Obj = [String:Any]
        guard let root = try JSONSerialization.jsonObject(with:data) as? Obj,
              let reply = root["req_0"] as? Obj,reply["code"] as? Int == 0,
              let info = reply["data"] as? Obj,let row = (info["midurlinfo"] as? [Obj])?.first,
              row["result"] as? Int == 0,let path = row["purl"] as? String,!path.isEmpty,
              let base = (info["sip"] as? [String])?.first(where:{$0.hasPrefix("https://")}),
              let url = URL(string:base+path),url.host?.hasSuffix(".qq.com") == true else { return nil }
        return url
    }
    if song.platform == "kg" {
        let url = URL(string:"https://wwwapi.kugou.com/yy/index.php?r=play/getdata&hash="+key)!
        let (data,_) = try await URLSession.shared.data(for:URLRequest(url:url,timeoutInterval:6))
        struct Response:Decodable { struct Audio:Decodable { let play_url:URL };let data:Audio }
        let stream = try JSONDecoder().decode(Response.self,from:data).data.play_url
        return stream.scheme == "https" ? stream : nil
    }
    guard !key.isEmpty,key.allSatisfy({$0.isNumber}) else { return nil }
    if song.platform == "wy" { return URL(string:"https://music.163.com/song/media/outer/url?id="+key+".mp3") }
    if song.platform == "kw",let url = URL(string:"https://www.kuwo.cn/api/v1/www/music/playUrl?mid="+key+"&type=music") {
        var request = URLRequest(url:url,timeoutInterval:5)
        request.setValue("https://www.kuwo.cn/",forHTTPHeaderField:"Referer")
        let (data,_) = try await URLSession.shared.data(for:request)
        struct Result:Decodable { struct Link:Decodable { let url:URL }; let data:Link }
        let stream = try JSONDecoder().decode(Result.self,from:data).data.url
        return stream.scheme == "https" ? stream : nil
    }
    return nil
}

extension Player {
    func directItem(_ song:Track) async throws -> AVPlayerItem {
        let local = library.filter { $0.sameSong(song) && $0.url?.isFileURL == true }
        for file in local {
            if let url = file.url,FileManager.default.fileExists(atPath:url.path),
               (try? await AVURLAsset(url:url).load(.isPlayable)) == true {
                try Task.checkCancellation()
                message = "已匹配本地音乐"
                return AVPlayerItem(url:url)
            }
        }
        try Task.checkCancellation()
        if song.platform == "wy" {
            let api = NetEase.current
            message = "正在获取网易云播放地址…"
            let result = try await api.link(song)
            try Task.checkCancellation()
            let fallback = api.port == nil && result == nil ? try await publicURL(song) : nil
            guard let url = result?.0 ?? fallback else {
                throw Problem("网易云未返回播放地址，请检查网络或前往官方页面查看播放权限。")
            }
            let asset = AVURLAsset(url:url)
            guard let duration = try? await asset.load(.duration),duration.seconds.isFinite,duration.seconds > 0,
                  (try? await asset.load(.isPlayable)) == true else { throw Problem(result == nil ? "网易云未返回可用播放地址，公开链接也无法加载。" : "已获取网易云地址，但音频加载失败。") }
            try Task.checkCancellation()
            if result?.1 == true || !acceptLength(duration.seconds,expected:song.seconds) {
                guard result?.1 == true || duration.seconds <= 61 else { throw Problem("音频时长与所选版本不符") }
                var clip = song
                clip.id = "preview:"+song.id
                clip.kind = "网易云试听"
                clip.url = url
                previewOption = clip
                throw Problem("网易云当前仅提供试听。")
            }
            message = result == nil ? "网易云 · 公开音频" : "网易云 API · 标准音质"
            return AVPlayerItem(asset:asset)
        }
        message = "正在匹配同名同歌手的公开音频…"
        let known = ([song]+results+queue).filter { ["kw","wy","tx","kg"].contains($0.platform) && $0.sameSong(song) }
        let token = generation
        previewLookup = Task {
            let matches = (try? await search(song.title+" "+song.artist,catalog:.hk)) ?? []
            guard generation == token,!Task.isCancelled else { return }
            previewOption = matches.first{song.sameSong($0) && $0.preview}
        }
        let stream = AsyncStream<(URL,String)> { continuation in
            let task = Task {
                await withTaskGroup(of:Void.self) { group in
                    for platform in ["wy","kw","tx","kg"] {
                        group.addTask {
                            var rows = known.filter{$0.platform == platform}
                            if rows.isEmpty {
                                rows = ((try? await domestic(song.title+" "+song.artist,platform)) ?? []).filter{$0.sameSong(song)}
                            }
                            var seen = Set<String>()
                            for row in rows where seen.insert(row.id).inserted {
                                guard !Task.isCancelled else { return }
                                guard let url = try? await publicURL(row) else { continue }
                                let asset = AVURLAsset(url:url)
                                guard let length = try? await asset.load(.duration),acceptLength(length.seconds,expected:song.seconds ?? row.seconds),
                                      (try? await asset.load(.isPlayable)) == true else { continue }
                                continuation.yield((url,platform))
                                return
                            }
                        }
                    }
                }
                continuation.finish()
            }
            let timer = Task {
                try? await Task.sleep(nanoseconds:12_000_000_000)
                if !Task.isCancelled { continuation.finish() }
            }
            continuation.onTermination = { _ in task.cancel();timer.cancel() }
        }
        for await (url,platform) in stream {
            try Task.checkCancellation()
            message = "已匹配"+(["wy":"网易云","kw":"酷我","tx":"QQ 音乐","kg":"酷狗"][platform] ?? platform)+"公开音频"
            return AVPlayerItem(url:url)
        }
        throw Problem("未找到可直放的全曲，可前往官方页面。")
    }
}
