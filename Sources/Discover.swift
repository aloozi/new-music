import Foundation

extension Track {
    var fingerprint:String { (artist+"|"+title).lowercased().filter { $0.isLetter || $0.isNumber || $0 == "|" } }
    var preview:Bool { kind.contains("试听") }
}
struct Taste {
    var scores = [String:Int]()
    var recent = Set<String>()
    var liked = Set<String>()
    init(_ hearts:[Track],_ history:[Track]) {
        for song in hearts {
            liked.insert(song.fingerprint)
            scores[song.artist,default:0] += 6
        }
        for (i,song) in history.enumerated() {
            scores[song.artist,default:0] += i < 10 ? 3 : 1
            if i < 5 { recent.insert(song.fingerprint) }
        }
    }
    func rank(_ pool:[Track],hidden:Set<String>)->[Track] {
        var seen = hidden
        var counts = [String:Int]()
        let rows = pool.filter { seen.insert($0.fingerprint).inserted }.map { t -> (Track,Int) in
            let n = counts[t.artist,default:0]
            counts[t.artist] = n+1
            var score = min(scores[t.artist,default:0],20) - n*4
            if recent.contains(t.fingerprint) { score -= 24 }
            if liked.contains(t.fingerprint) { score -= 8 }
            return (t,score)
        }
        return rows.sorted{$0.1 > $1.1}.prefix(30).map{$0.0}
    }
}
