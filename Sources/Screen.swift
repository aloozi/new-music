import SwiftUI
import AVFoundation

let mint = Color(red:0.48,green:1,blue:0.82)
let tabs = ["正在播放","搜索","我喜欢","本地音乐","音源管理"]
let symbols = ["waveform","magnifyingglass","heart","folder","slider.horizontal.3"]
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
    var list:[Track] {
        switch p.tab {
        case tabs[1]: return p.results
        case tabs[2]: return p.hearts
        case tabs[3]: return p.library
        default: return p.queue
        }
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:0) {
                sidebar
                VStack(spacing:24) {
                    HStack {
                        Image(systemName:"magnifyingglass")
                        TextField(p.source.isEmpty ? "搜索歌曲、歌手 · Apple 试听" : "搜索网易云歌曲 · LX",text:$p.query)
                            .textFieldStyle(.plain).onSubmit { p.find() }
                        if !p.query.isEmpty { Button { p.query = "";p.resetSearch() } label:{ Image(systemName:"xmark.circle.fill") } }
                    }.padding(12).frame(maxWidth:355).background(.white.opacity(0.09),in:Capsule())
                    .frame(maxWidth:.infinity,alignment:.leading)
                    if p.tab == tabs[4] { sources }
                    else if p.tab == tabs[0] {
                        HStack(spacing:40) {
                            feature.frame(maxWidth:.infinity)
                            tracks.frame(minWidth:275,maxWidth:330)
                        }
                    } else { tracks }
                    if !p.message.isEmpty {
                        HStack { Text(p.message).lineLimit(2); Button("关闭"){p.message = ""} }.foregroundStyle(.orange)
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
    }
    var sidebar:some View {
        VStack(alignment:.leading,spacing:10) {
            Label("潮汐音乐",systemImage:"waveform").font(.title2.bold()).foregroundStyle(mint).padding(.bottom,33).padding(.leading,12)
            ForEach(tabs.indices,id:\.self) { i in
                if i == 2 { Text("我的音乐").font(.caption).foregroundStyle(.secondary).padding(.top,20).padding(.leading,12) }
                if i == 4 { Spacer() }
                Button { p.tab = tabs[i] } label:{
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
            Text(p.current.artist).font(.title3).foregroundStyle(.secondary).lineLimit(1)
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
                if p.tab == tabs[3] || p.tab == tabs[0] {
                    Button { p.pick(script:false) } label:{ Label("导入",systemImage:"plus") }.foregroundStyle(mint)
                }
            }
            if p.searching { ProgressView() }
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
                                        Text(t.artist+" · "+t.kind).font(.caption).foregroundStyle(.secondary)
                                    }.lineLimit(1)
                                    Spacer()
                                    if selected { Image(systemName:"waveform").foregroundStyle(mint) }
                                }.contentShape(Rectangle())
                            }
                            heart(t)
                        }.padding(10).background(selected ? .white.opacity(0.09) : .clear,in:RoundedRectangle(cornerRadius:12))
                        .contextMenu {
                            Button("添加到播放队列") { if !p.queue.contains(where:{$0.id == t.id}) { p.queue.append(t) } }
                            if t.kind == "本地" { Button("从本地列表移除") { p.library.removeAll{$0.id == t.id};p.save(p.library,"library") } }
                        }
                    }
                }
            }
        }.padding(.vertical,16)
    }
    var sources:some View {
        VStack(alignment:.leading,spacing:22) {
            Text("音源管理").font(.largeTitle.bold())
            Text(p.source.isEmpty ? "当前使用 Apple Music 试听片段" : "当前使用 LX · "+p.sourceName).foregroundStyle(mint)
            Text("本地音乐和内置曲目可离线播放。导入脚本后，搜索切换到网易云曲库，播放时调用脚本的 wy / musicUrl 接口。仅支持部分 LX 脚本。")
            HStack {
                Button("导入 .js 文件"){p.pick(script:true)}.buttonStyle(.borderedProminent).foregroundStyle(.black)
                if !p.source.isEmpty { Button("切回 Apple 试听"){p.source = "";p.resetSearch()}.buttonStyle(.bordered) }
            }
            Link("查看 pdone 音源项目 ↗",destination:URL(string:"https://github.com/pdone/lx-music-source")!)
            Text("仅使用可信脚本及有权播放的内容。脚本将在退出应用后停用。").foregroundStyle(.secondary)
            Spacer()
        }.frame(maxWidth:.infinity,alignment:.leading)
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
                    Button { p.tab = tabs[0] } label:{ Image(systemName:"list.bullet") }
                }.font(.title3)
                HStack {
                    Text(clock(p.progress))
                    Slider(value:Binding(get:{min(p.progress,max(1,p.duration))},set:{v in p.progress = v;p.audio.seek(to:CMTime(seconds:v,preferredTimescale:600))}),in:0...max(1,p.duration)).disabled(p.duration == 0)
                    Text(clock(p.duration))
                }.font(.caption.monospacedDigit()).foregroundStyle(.secondary).controlSize(.small)
            }
            HStack { Image(systemName:"speaker.wave.2.fill");Slider(value:$p.volume).frame(width:110) }.frame(width:210,alignment:.trailing)
        }.padding(.horizontal,28).padding(.vertical,16)
    }
}
