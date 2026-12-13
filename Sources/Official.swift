import SwiftUI
import WebKit

struct OfficialPage:NSViewRepresentable {
    let url:URL
    func makeNSView(context:Context)->WKWebView {
        let view = WKWebView()
        view.load(URLRequest(url:url))
        return view
    }
    func updateNSView(_ view:WKWebView,context:Context) {}
    static func dismantleNSView(_ view:WKWebView,coordinator:()) {
        view.pauseAllMediaPlayback(completionHandler:nil)
        view.stopLoading()
    }
}
struct OfficialPlayer:View {
    let song:Track
    @Environment(\.dismiss) var dismiss
    var body:some View {
        if let url = song.official {
            VStack(spacing:0) {
                HStack {
                    Text("网易云音乐官网 · "+song.title).font(.headline)
                    Spacer()
                    Link("用浏览器打开 ↗",destination:url)
                    Button("关闭"){dismiss()}.keyboardShortcut(.cancelAction)
                }.padding()
                OfficialPage(url:url)
            }.frame(width:940,height:610)
        }
    }
}
