import SwiftUI
import AVFoundation

@main struct Tide:App {
    init() {
        if CommandLine.arguments.contains("--source") { runSource();exit(0) }
        if CommandLine.arguments.contains("--test") {
            do {
                for track in Track.demos {
                    let url = try track.demoURL()
                    let audio = try AVAudioFile(forReading:url)
                    precondition(audio.length == 768000)
                    try FileManager.default.removeItem(at:url)
                    precondition(NSImage(named:"cover\(track.theme)") != nil)
                }
                let code = """
                lx.on('request',async ({info})=>'https://example.org/'+info.musicInfo.songmid+'/'+info.type);
                lx.send('inited',{sources:{wy:{qualitys:['128k']}}});
                """
                let url = try resolve(Job(code:code,track:Track(id:"wy:42",title:"test",artist:"A")))
                precondition(url.absoluteString == "https://example.org/42/128k")
                let lines = Verse.parse("[offset:100]\n[00:12.50][00:03.25]abc\n[01:01.500]end")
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
                print("PASS: Audius filtering, audio, artwork, LX, LRC, ranking, deduplication, hidden tracks, Deezer, radio")
                exit(0)
            } catch { print(error);exit(1) }
        }
    }
    var body:some Scene {
        Window("潮汐音乐",id:"main") { Screen() }.windowStyle(.hiddenTitleBar).defaultSize(width:1160,height:760)
    }
}
