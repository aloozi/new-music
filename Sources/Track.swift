import AVFoundation
struct Track: Codable, Identifiable, Equatable {
    var id:String
    var title:String
    var artist:String
    var url:URL?
    var image:URL?
    var theme:Int = 0
    var kind:String = "原创"
    var metadata:[String:String]?
    static let demos = ["日落之后","薄荷海岸","失重星球"].enumerated().map {
        Track(id:"demo\($0.offset)",title:$0.element,artist:"Tide Studio",theme:$0.offset)
    }
    func demoURL() throws -> URL {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("tide-\(UUID()).caf")
        let format = AVAudioFormat(standardFormatWithSampleRate:24000,channels:1)!
        let file = try AVAudioFile(forWriting:path,settings:format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:12000)!
        buffer.frameLength = 12000
        let samples = buffer.floatChannelData![0]
        let chords = [[0,7,9,5],[5,7,4,9],[9,5,0,7]][theme]
        for beat in 0..<64 {
            let root = chords[(beat/8)%4]
            let triad = [0,root == 9 || root == 4 ? 3 : 4,7,12]
            let note = triad[[0,2,1,3,2,1,0,2][beat%8]]
            let base = 130.8128 * pow(2, Double(root+theme*2)/12)
            let lead = base*pow(2,Double(note+12)/12)
            for j in 0..<12000 {
                let t = Double(j)/24000
                let a = t*2*Double.pi
                let envelope = min(1,t*100,(0.5-t)*30)
                let bell = sin(a*lead)+0.22*sin(a*lead*2.003)
                let bass = sin(a*base/2)+0.4*sin(a*base*1.5)
                let kick = beat%2 == 0 ? sin(a*(48+55*exp(-22*t)))*exp(-11*t) : 0
                samples[j] = Float(envelope*(bell*0.18*exp(-4*t)+bass*0.12+kick*0.22))
            }
            try file.write(from:buffer)
        }
        return path
    }
}
