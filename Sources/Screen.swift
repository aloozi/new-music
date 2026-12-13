import SwiftUI
import AVFoundation

let mint = Color(red:0.48,green:1,blue:0.82)
let tabs = ["正在播放","搜索","我喜欢","本地音乐","音源管理","为你推荐","最近播放"]
let symbols = ["waveform","magnifyingglass","heart","folder","slider.horizontal.3","sparkles","clock"]
func clock(_ seconds:Double)->String { String(format:"%02d:%02d",Int(seconds)/60,Int(seconds)%60) }
struct Cover:View {
    let song:Track
    var body:some View {
        AsyncImage(url:song.image) { phase in
            if let image = phase.image { image.resizable().scaledToFill() }
            else { Image(nsImage:NSImage(named:"cover\(song.theme)") ?? NSImage()).resizable().scaledToFill() }
        }.aspectRatio(1,contentMode:.fit).clipped()
    }
}
struct Screen:View {
    @StateObject var p = Player()
    @AppStorage("neteasePort") var neteasePort = 0
    @State private var website:Track?
    @State private var apiPort = "3000"
    var list:[Track] {
        switch p.tab {
        case tabs[1]: return p.results
        case tabs[2]: return p.hearts
        case tabs[3]: return p.library
        case tabs[5]: return p.picks
        case tabs[6]:
            var seen = Set<String>()
            return p.history.filter { seen.insert($0.id).inserted }
        default: return p.queue
        }
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                sidebar
                VStack(spacing:24) {
                    HStack(spacing:16) {
                    HStack {
                        Image(systemName:"magnifyingglass")
                        TextField(p.catalog == .radio ? "搜索频道、风格" : "搜索歌曲、歌手",text:$p.query)
                            .textFieldStyle(.plain).onSubmit { p.find() }
                        if !p.query.isEmpty { Button { p.query = "";p.resetSearch() } label:{ Image(systemName:"xmark.circle.fill") } }
                    }.padding(12).frame(maxWidth:355).background(.white.opacity(0.09),in:Capsule())
                    .frame(maxWidth:.infinity,alignment:.leading)
                    Menu {
                        ForEach(Catalog.allCases) { choice in
                            Button(choice.rawValue + ([.us,.hk,.jp,.deezer].contains(choice) ? " · 试听" : "")){ p.select(choice) }
                        }
                    } label: { Label(p.catalog.rawValue + ([.us,.hk,.jp,.deezer].contains(p.catalog) ? " · 试听" : ""),systemImage:"antenna.radiowaves.left.and.right") }
                    .frame(width:185)
                    Button {
                        p.showLyrics = p.tab != tabs[0] || !p.showLyrics; p.tab = tabs[0]
                    } label: { Label(p.showLyrics && p.tab == tabs[0] ? "队列" : "歌词",systemImage:p.showLyrics && p.tab == tabs[0] ? "list.bullet" : "quote.bubble") }
                    .foregroundStyle(mint)
                    }
                    if p.tab == tabs[4] { sources }
                    else if p.tab == tabs[0] {
                        HStack(spacing:40) {
                            feature.frame(maxWidth:.infinity)
                            if p.showLyrics { LyricPanel(p:p).frame(minWidth:342,maxWidth:450) }
                            else { tracks.frame(minWidth:275,maxWidth:330) }
                        }
                    } else { tracks }
                    if !p.message.isEmpty {
                        HStack { Text(p.message).lineLimit(2)
                            if let clip = p.previewOption,!p.loading { Button(clip.kind.contains("网易云") ? "网易云试听" : "Apple 试听"){p.play(clip)}.foregroundStyle(mint) }
                            if p.current.platform == "wy" {
                                if !p.signedIn && neteasePort == 0 && !p.loading { Button("扫码登录"){ p.accountOpen = true }.foregroundStyle(mint) }
                                Button("官网播放"){ if p.playing { p.toggle() };website = p.current }.foregroundStyle(mint)
                            } else if let url = p.current.official { Link("官方播放 ↗",destination:url).foregroundStyle(mint) }
                            Button("关闭"){p.message = ""} }.foregroundStyle(.orange)
                    }
                }.padding(36).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            Divider()
            controls.background(.black.opacity(0.32))
        }
        .buttonStyle(.plain).preferredColorScheme(.dark).tint(mint)
        .background {
            ZStack {
                Color(red:0.06,green:0.06,blue:0.09)
                Cover(song:p.current).scaleEffect(2).blur(radius:95).opacity(0.32)
                LinearGradient(colors:[.clear,.black.opacity(0.52)],startPoint:.top,endPoint:.bottom)
            }.ignoresSafeArea().clipped()
        }
        .frame(minWidth:990,minHeight:680)
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("TideServiceEnded"))) { _ in p.signedIn = false;p.serviceStatus = "等待重连" }
        .sheet(isPresented:$p.accountOpen) { AccountPanel(player:p) }
        .sheet(item:$website){ OfficialPlayer(song:$0) }
    }
    var sidebar:some View {
        VStack(alignment:.leading,spacing:10) {
            Label("潮汐音乐",systemImage:"waveform").font(.title2.bold()).foregroundStyle(mint).padding(.bottom,33).padding(.leading,12)
            ForEach([0,5,1,2,6,3,4],id:\.self) { i in
                if i == 2 { Text("我的音乐").font(.caption).foregroundStyle(.secondary).padding(.top,20).padding(.leading,12) }
                if i == 4 { Spacer() }
                Button { p.tab = tabs[i]; if i == 1 && p.results.isEmpty { p.find() }; if i == 5 { p.recommend() }; if i == 0 { p.showLyrics = false } } label:{
                    Label(tabs[i],systemImage:symbols[i]).font(.system(size:15,weight:.medium))
                        .padding(13).frame(maxWidth:.infinity,alignment:.leading)
                        .foregroundStyle(p.tab == tabs[i] ? mint : .white.opacity(0.72))
                        .background(p.tab == tabs[i] ? mint.opacity(0.12) : .clear,in:RoundedRectangle(cornerRadius:12))
                        .contentShape(Rectangle())
                }
            }
        }.padding(17).padding(.top,30).frame(width:184).background(.black.opacity(0.28))
    }
    var feature:some View {
        VStack(alignment:.leading,spacing:12) {
            Spacer()
            Cover(song:p.current).frame(maxWidth:440,maxHeight:440).clipShape(RoundedRectangle(cornerRadius:22))
                .shadow(color:.black.opacity(0.35),radius:24,y:14).padding(.bottom,12)
            HStack {
                Text(p.current.title).font(.system(size:30,weight:.bold)).lineLimit(1)
                Spacer()
                heart(p.current).font(.title)
            }
            Text(p.current.artist+" · "+p.current.displayKind).font(.title3).foregroundStyle(.secondary).lineLimit(1)
            Spacer()
        }
    }
    func heart(_ t:Track)->some View {
        let liked = p.hearts.contains{$0.id == t.id}
        return Button { p.like(t) } label:{
            Image(systemName:liked ? "heart.fill" : "heart").foregroundStyle(liked ? .pink : .white.opacity(0.68))
        }.help(liked ? "取消喜欢" : "我喜欢")
    }
    var tracks:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Text(p.tab == tabs[0] ? "播放队列" : p.tab).font(.title2.bold())
                Text("\(list.count)").foregroundStyle(.secondary)
                Spacer()
                if p.tab == tabs[5] {
                    Button { p.recommend() } label:{ Label("换一批",systemImage:"arrow.clockwise") }.foregroundStyle(mint)
                    if !p.hidden.isEmpty { Button("恢复已隐藏"){ p.hidden = [];UserDefaults.standard.removeObject(forKey:"hidden");p.recommend() } }
                }
                if p.tab == tabs[6] && !p.history.isEmpty {
                    Button("清空记录"){ p.history = [];p.save([],"history") }
                }
                if p.tab == tabs[3] || p.tab == tabs[0] {
                    Button { p.pick() } label:{ Label("导入",systemImage:"plus") }.foregroundStyle(mint)
                }
            }
            if p.tab == tabs[5] {
                HStack { if p.refreshing { ProgressView().controlSize(.small) };Text(p.reason).lineLimit(2).foregroundStyle(.secondary) }
            }
            if p.tab == tabs[1] && !p.searchStatus.isEmpty {
                Text(p.searchStatus).font(.caption).foregroundStyle(.secondary)
            }
            if p.tab == tabs[1] && p.searching { ProgressView().controlSize(.small) }
            else if p.tab == tabs[1] && list.isEmpty && p.searchStatus.contains("已响应 0/") { Text("曲库连接失败，请检查网络后重试") }
            else if list.isEmpty && p.tab == tabs[6] { Text("播放超过 5 秒后，歌曲会出现在这里。").foregroundStyle(.secondary) }
            else if list.isEmpty && p.tab == tabs[5] { Text("换一批或恢复已隐藏曲目").foregroundStyle(.secondary) }
            else if list.isEmpty {
                Text(p.tab == tabs[1] ? (p.query.isEmpty ? "在上方输入歌名，按回车搜索" : "暂无结果，换个关键词试试") : p.tab == tabs[2] ? "点歌曲旁的爱心，收藏喜欢的音乐" : "点击导入，选择 Mac 上的音频文件").foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(spacing:6) {
                    ForEach(list) { t in
                        let selected = t.id == p.current.id
                        HStack(spacing:12) {
                            Button {
                                p.queue = list
                                p.play(t)
                            } label:{
                                HStack(spacing:12) {
                                    Cover(song:t).frame(width:46,height:46).clipShape(RoundedRectangle(cornerRadius:8))
                                    VStack(alignment:.leading,spacing:5) {
                                        Text(t.title).font(.headline).foregroundStyle(selected ? mint : .white)
                                        Text(t.artist+" · "+t.displayKind).font(.caption).foregroundStyle(.secondary)
                                    }.lineLimit(1)
                                    Spacer()
                                    if selected { Image(systemName:"waveform").foregroundStyle(mint) }
                                }.contentShape(Rectangle())
                            }
                            if p.tab == tabs[5] {
                                Button { p.hide(t) } label:{ Image(systemName:"minus.circle") }.help("不感兴趣")
                            }
                            heart(t)
                        }.padding(10).background(selected ? .white.opacity(0.09) : .clear,in:RoundedRectangle(cornerRadius:12))
                        .contextMenu {
                            if let url = t.official { Link("在官方页面打开",destination:url) }
                            Button("添加到播放队列") { if !p.queue.contains(where:{$0.id == t.id}) { p.queue.append(t) } }
                            if t.kind == "本地" { Button("从本地列表移除") { p.library.removeAll{$0.id == t.id};p.save(p.library,"library") } }
                        }
                    }
                }
            }
        }.padding(.vertical,16)
    }
    var sources:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("音源管理").font(.title.bold())
                Link("Kevin MacLeod · incompetech.com · CC BY 4.0 ↗",destination:URL(string:"https://incompetech.com/music/royalty-free/licenses/")!)
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
                    ForEach(Catalog.allCases) { item in
                        Button { p.select(item) } label:{
                            HStack {
                                VStack(alignment:.leading,spacing:6) {
                                    Text(item.rawValue).font(.headline)
                                    Text(item.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName:p.catalog == item ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(p.catalog == item ? mint : .white.opacity(0.4))
                            }.padding(14).background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:12)).contentShape(Rectangle())
                        }
                    }
                }
                HStack {
                    Text("网易云 API").font(.headline)
                    Text(neteasePort == 0 ? "内置 · "+p.serviceStatus : "127.0.0.1:"+String(neteasePort)).foregroundStyle(mint)
                    Spacer()
                    Button("内置服务"){ neteasePort = 0;p.select(.lx) }.buttonStyle(.bordered)
                    TextField("端口",text:$apiPort).frame(width:64)
                    Button("连接本机 API"){
                        if let n = Int(apiPort),(1...65535).contains(n) { neteasePort = n;p.select(.lx) }
                        else { p.message = "端口范围为 1–65535" }
                    }.buttonStyle(.bordered)
                }
                if neteasePort == 0 {
                    HStack {
                        if p.signedIn {
                            Text("网易云已登录")
                            Button("退出登录"){ Task { _ = try? await Embedded.shared.call("logout");p.signedIn = false } }.buttonStyle(.bordered)
                        } else {
                            Button("网易云扫码登录"){ p.accountOpen = true }.buttonStyle(.borderedProminent)
                        }
                        Text("登录仅本次运行有效。").foregroundStyle(.secondary)
                    }
                }
                Text("默认使用内置服务，按歌曲 ID 播放和获取歌词。也可选用自行部署的本机服务。").font(.caption).foregroundStyle(.secondary)
                Text("其他国内曲库自动匹配同名、同歌手的本地文件和平台公开音频。无法直接播放时可前往官方页面。仅标有试听的选项播放片段。").foregroundStyle(.secondary)
                Divider()
                Toggle("在线歌曲自动匹配歌词 · LRCLIB",isOn:$p.autoLyrics)
                    .onChange(of:p.autoLyrics) { _,_ in p.loadLyrics() }
                Text("开启后向 LRCLIB 发送歌名和歌手。本地文件只在手动匹配时联网。推荐会向当前曲库查询常听歌手，收藏和播放记录保存在此 Mac。").font(.caption).foregroundStyle(.secondary)
            }.padding(.trailing,10)
        }
    }
    var controls:some View {
        HStack(spacing:20) {
            Button {p.tab = tabs[0]} label:{
                HStack {
                    Cover(song:p.current).frame(width:54,height:54).cornerRadius(9)
                    VStack(alignment:.leading,spacing:5) { Text(p.current.title).bold();Text(p.current.artist).foregroundStyle(.secondary) }.lineLimit(1)
                }
            }.frame(width:210,alignment:.leading)
            VStack(spacing:8) {
                HStack(spacing:26) {
                    Button { p.mode = (p.mode+1)%3 } label:{ Image(systemName:["repeat","shuffle","repeat.1"][p.mode]) }.help(["列表循环","随机播放","单曲循环"][p.mode])
                    Button { p.step(-1) } label:{ Image(systemName:"backward.end.fill") }
                    Button { p.toggle() } label:{
                        Image(systemName:p.loading ? "ellipsis.circle" : p.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size:44)).foregroundStyle(mint)
                    }.disabled(p.loading).keyboardShortcut(.space,modifiers:[])
                    Button { p.step(1) } label:{ Image(systemName:"forward.end.fill") }
                    Button { p.tab = tabs[0];p.showLyrics = false } label:{ Image(systemName:"list.bullet") }
                }.font(.title3)
                HStack {
                    Text(clock(p.progress))
                    if p.current.kind == "直播" {
                        Rectangle().fill(mint.opacity(0.5)).frame(height:2)
                    } else {
                        Slider(value:Binding(get:{min(p.progress,max(1,p.duration))},set:{p.seek($0)}),in:0...max(1,p.duration)).disabled(p.duration == 0)
                    }
                    Text(p.current.kind == "直播" ? "直播" : clock(p.duration))
                }.font(.caption.monospacedDigit()).foregroundStyle(.secondary).controlSize(.small)
            }
            HStack { Image(systemName:"speaker.wave.2.fill");Slider(value:$p.volume).frame(width:110) }.frame(width:210,alignment:.trailing)
        }.padding(.horizontal,28).padding(.vertical,16)
    }
}

struct LyricPanel:View {
    @ObservedObject var p:Player
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Text("歌词").font(.title2.bold())
                Spacer()
                if p.current.kind != "直播" {
                    Button("联网匹配"){ p.loadLyrics(force:true) }.help("向 LRCLIB 发送歌名与歌手")
                    Button("导入 LRC"){ p.importLyrics() }.foregroundStyle(mint)
                }
            }
            Text(p.lyricStatus).font(.caption).foregroundStyle(.secondary)
            if p.verses.isEmpty {
                Spacer()
                Image(systemName:"quote.bubble").font(.largeTitle).foregroundStyle(.secondary).frame(maxWidth:.infinity)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical,showsIndicators:false) {
                        LazyVStack(alignment:.leading,spacing:22) {
                            ForEach(p.verses.indices,id:\.self) { i in
                                let v = p.verses[i]
                                Button {
                                    if p.current.preview { p.sync(v.time-p.progress) }
                                    else { p.seek(v.time-p.offset) }
                                } label:{
                                    Text(v.text).font(.system(size:20,weight:.semibold))
                                        .foregroundStyle(p.activeVerse == i ? mint : .white.opacity(0.48))
                                        .multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
                                        .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                                }.id(i)
                            }
                        }.padding(.vertical,105)
                    }
                    .onChange(of:p.activeVerse,initial:true) { _,idx in
                        withAnimation(.easeInOut(duration:0.32)) { proxy.scrollTo(idx ?? 0,anchor:.center) }
                    }
                }.id(p.current.id)
                Text(p.current.preview ? "试听从歌曲中段开始时，点击正在唱的那一句对齐" : "点击歌词跳转到对应时间").font(.caption).foregroundStyle(.secondary)
                HStack(spacing:16) {
                    Button("− 0.5 秒"){p.sync(p.offset-0.5)}
                    Text(String(format:"%+.1f s",p.offset)).monospacedDigit().foregroundStyle(mint)
                    Button("+ 0.5 秒"){p.sync(p.offset+0.5)}
                    Spacer()
                    Button("重置"){p.sync(0)}
                }
            }
        }.padding(.vertical,14)
    }
}
