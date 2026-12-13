import SwiftUI
import AVFoundation

@main struct Tide:App {
    init() {
        if CommandLine.arguments.contains("--test") {
            do {
                for track in Track.demos {
                    let url = try track.demoURL()
                    let audio = try AVAudioFile(forReading:url)
                    precondition(audio.length == 768000)
                    try FileManager.default.removeItem(at:url)
                    precondition(NSImage(named:"cover\(track.theme)") != nil)
                }
                let lines = Verse.parse("[offset:100]\n[00:12.50][00:03.25]abc\n[01:01.500]end")
                let api = NetEase(port:3000)
                let request = api.request("/cloudsearch",["keywords":"林俊杰 + 背对背拥抱"],"cloudsearch/pc",[:])
                precondition(request.url?.host == "127.0.0.1" && request.url?.port == 3000 && request.url?.path == "/cloudsearch" && !request.httpShouldHandleCookies)
                let cloud = #"{"result":{"songs":[{"id":26305547,"name":"背对背拥抱","ar":[{"name":"林俊杰"}],"al":{"name":"100天","picUrl":"https://example.org/p.jpg"},"dt":234000}]}}"#
                let hit = try domesticRows(Data(cloud.utf8),"wy")
                precondition(hit.first?.seconds == 234 && hit.first?.artist == "林俊杰" && hit.first?.image?.host == "example.org")
                let stream = #"{"data":[{"id":42,"url":"http://m7.music.126.net/a.mp3","code":200,"freeTrialInfo":null}]}"#
                let link = try NetEase.parseLink(Data(stream.utf8),id:42)
                let wrong = try NetEase.parseLink(Data(stream.utf8),id:43)
                precondition(link?.0.scheme == "https" && link?.1 == false && wrong == nil)
                let trial = try NetEase.parseLink(Data(#"{"data":[{"id":42,"url":"https://example.org/p.mp3","freeTrialInfo":{"end":30}}]}"#.utf8),id:42)
                let denied = try NetEase.parseLink(Data(#"{"data":[{"id":42,"url":null,"code":404}]}"#.utf8),id:42)
                precondition(trial?.1 == true && denied == nil)
                print("PASS: NetEase cloudsearch, localhost API, track ID, metadata, preview and null URL")
                let fixtures = [
                    ("wy", #"{"result":{"songs":[{"id":42,"name":"晴天","artists":[{"name":"周杰伦"}]}]}}"#),
                    ("tx", #"{"data":{"song":{"list":[{"songmid":"TX1","songname":"晴天","singer":[{"name":"周杰倫"}]}]}}}"#),
                    ("kg", #"{"data":{"info":[{"hash":"ABC","audio_id":32,"songname":"晴天","singername":"周杰伦"}]}}"#),
                    ("kw", #"{"abslist":[{"MUSICRID":"MUSIC_123","SONGNAME":"晴天","ARTIST":"周杰伦"}]}"#)
                ]
                let parsed = try fixtures.flatMap { try domesticRows(Data($0.1.utf8),$0.0) }
                precondition(parsed.map(\.id) == ["wy:42","tx:TX1","kg:ABC","kw:123"])
                let cover = Track(id:"am:2",title:"晴天 (翻唱)",artist:"小明",kind:"Apple HK 试听")
                let live = Track(id:"am:3",title:"晴天 (Live)",artist:"周杰伦",kind:"Apple HK 试听")
                let pool = [cover,live,Track.demos[0]]+parsed+parsed
                for q in ["晴天 周杰伦","周杰倫 - 晴天","周杰伦晴天","晴天"] {
                    let result = ranked(pool,query:q)
                    precondition(result.prefix(4).map(\.id) == parsed.map(\.id) && result.count <= 6)
                }
                precondition(ranked(pool,query:"晴天 翻唱") == [cover])
                precondition(parsed[0].sameSong(parsed[1]) && !parsed[0].sameSong(live))
                precondition(parsed[1].official?.host == "y.qq.com")
                precondition(!parsed[0].sameSong(cover))
                precondition(acceptLength(231,expected:232) && !acceptLength(30,expected:232))
                print("PASS: exact song fallback, duration filtering, official links")
                precondition(lines.count == 3 && lines[0].time == 3.15 && lines[1].time == 12.4)
                let a = Track(id:"a",title:"a",artist:"A")
                let b = Track(id:"b",title:"b",artist:"B")
                let c = Track(id:"c",title:"c",artist:"A")
                let taste = Taste([a],[a])
                precondition(taste.rank([a,b,c,c],hidden:[]) == [c,b,a])
                precondition(taste.rank([b,c],hidden:[c.fingerprint]) == [b])
                let response = #"{"data":[{"id":123,"title":"A","artist":{"name":"B"},"preview":"https://example.org/t.mp3"}]}"#
                let tracks = try deezerTracks(Data(response.utf8))
                precondition(tracks.first?.id == "dz:123" && stations.count == 6)
                let sample = #"{"data":[{"id":"Abc12","title":"One","user":{"name":"Artist"},"duration":252,"is_streamable":true},{"id":"Def34","title":"Two","user":{"name":"Artist"},"duration":220,"is_streamable":true,"is_stream_gated":true},{"id":"Ghi56","title":"Three","user":{"name":"Artist"},"duration":30,"is_streamable":true}]}"#
                let full = try audiusRows(Data(sample.utf8))
                precondition(full.count == 1 && full[0].kind == "全曲 · 4:12" && full[0].url?.path == "/v1/tracks/Abc12/stream")
                print("PASS: Audius filtering, audio, artwork, LRC, ranking, deduplication, hidden tracks, Deezer, radio")
                exit(0)
            } catch { print(error);exit(1) }
        }
    }
    var body:some Scene {
        Window("潮汐音乐",id:"main") { Screen() }.windowStyle(.hiddenTitleBar).defaultSize(width:1160,height:760)
    }
}
