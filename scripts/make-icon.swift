import AppKit
import Foundation
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let dir = root.appendingPathComponent("build/AppIcon.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(calibratedRed: r/255, green: g/255, blue: b/255, alpha: 1) }
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let transform = NSAffineTransform(); transform.scale(by: CGFloat(pixels)/512); transform.concat()
        color(9,17,25).setFill(); NSBezierPath(roundedRect: NSRect(x:16,y:16,width:480,height:480), xRadius:112,yRadius:112).fill()
        let eye = NSBezierPath(); eye.move(to: NSPoint(x:76,y:256))
        eye.curve(to:NSPoint(x:436,y:256), controlPoint1:NSPoint(x:196,y:393.33), controlPoint2:NSPoint(x:316,y:393.33))
        eye.curve(to:NSPoint(x:76,y:256), controlPoint1:NSPoint(x:316,y:118.67), controlPoint2:NSPoint(x:196,y:118.67))
        eye.close(); eye.lineWidth = 15; color(86,118,131).setStroke(); eye.stroke()
        let bond = NSBezierPath(); bond.move(to:NSPoint(x:184,y:207)); bond.line(to:NSPoint(x:256,y:321)); bond.line(to:NSPoint(x:328,y:223)); bond.lineWidth = 19; bond.lineCapStyle = .round; bond.lineJoinStyle = .round; color(117,227,200).setStroke(); bond.stroke()
        for (x,y,r,light) in [(184.0,207.0,29.0,false),(256.0,321.0,36.0,true),(328.0,223.0,26.0,false)] {
            (light ? color(214,255,243) : color(117,227,200)).setFill(); NSBezierPath(ovalIn: NSRect(x:x-r,y:y-r,width:2*r,height:2*r)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let data = rep.representation(using:.png,properties:[:])!
        try data.write(to:dir.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
        if pixels == 1024 { try data.write(to:root.appendingPathComponent("Resources/logo.png")) }
    }
}
