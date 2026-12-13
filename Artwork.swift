import AppKit
let root = URL(fileURLWithPath: CommandLine.arguments[1])
func rgb(_ n: Int) -> NSColor {
    NSColor(srgbRed: Double(n>>16)/255, green: Double(n>>8&255)/255, blue: Double(n&255)/255, alpha: 1)
}
for (i,colors) in [[0x241941,0xe36e83,0xffbd86,0x271935],[0x062940,0x1dbfbd,0xbaffda,0x071b32],[0x291453,0x916ce1,0xffaddc,0x141333],[0x121020,0x25213a,0x87ffcf,0]].enumerated() {
    let image = NSImage(size:NSSize(width:900,height:900))
    image.lockFocus()
    let rect = NSRect(x:0,y:0,width:900,height:900)
    if i == 3 { NSBezierPath(roundedRect:rect.insetBy(dx:55,dy:55),xRadius:180,yRadius:180).addClip() }
    NSGradient(colors:colors.prefix(2).map(rgb))!.draw(in:rect,angle:-90)
    rgb(colors[2]).setFill()
    if i == 3 {
        for (k,h) in [150,295,480,330,215,330,150].enumerated() {
            NSBezierPath(roundedRect:NSRect(x:181+k*80,y:450-h/2,width:58,height:h),xRadius:29,yRadius:29).fill()
        }
    } else {
        NSBezierPath(ovalIn:NSRect(x:305,y:350,width:290,height:290)).fill()
        for j in 0..<6 {
            let p = NSBezierPath()
            p.move(to:.zero)
            for x in 0...900 {
                let a = Double(x)/97 + Double(j*4+i)
                let ripple = 41*sin(a)+18*sin(a*2.4)+7*sin(a*5)+3*sin(a*12)
                p.line(to:NSPoint(x:Double(x),y:Double(371-j*59)+ripple+abs(Double(x)-450)*0.23))
            }
            p.line(to:NSPoint(x:900,y:0))
            rgb(colors[3]).withAlphaComponent(0.31+Double(j)*0.11).setFill()
            p.fill()
        }
        for _ in 0..<50000 {
            NSColor.white.withAlphaComponent(.random(in:0.02...0.15)).setFill()
            NSRect(x:.random(in:0...900),y:.random(in:0...900),width:1.4,height:1.4).fill()
        }
        for _ in 0..<120 {
            NSColor.white.withAlphaComponent(.random(in:0.25...0.8)).setFill()
            NSBezierPath(ovalIn:NSRect(x:.random(in:0...900),y:.random(in:580...900),width:2,height:2)).fill()
        }
    }
    image.unlockFocus()
    let data = NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.png,properties:[:])!
    try data.write(to:root.appendingPathComponent(i == 3 ? "Tide.png" : "cover\(i).png"))
}
let icon = NSImage(contentsOf:root.appendingPathComponent("Tide.png"))!
var chunks = Data()
func size(_ n:Int) -> Data {
    var value = UInt32(n).bigEndian
    return Data(bytes:&value,count:4)
}
for (code,side) in [("ic07",128),("ic08",256),("ic09",512),("ic10",1024)] {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:side,pixelsHigh:side,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
    icon.draw(in:NSRect(x:0,y:0,width:side,height:side))
    NSGraphicsContext.restoreGraphicsState()
    let png = rep.representation(using:.png,properties:[:])!
    chunks += Data(code.utf8)+size(8+png.count)+png
}
try (Data("icns".utf8)+size(8+chunks.count)+chunks).write(to:root.appendingPathComponent("Tide.icns"))
