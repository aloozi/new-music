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
                print("PASS: audio, artwork, LX")
                exit(0)
            } catch { print(error);exit(1) }
        }
    }
    var body:some Scene {
        Window("潮汐音乐",id:"main") { Screen() }.windowStyle(.hiddenTitleBar).defaultSize(width:1160,height:760)
    }
}
