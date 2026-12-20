import AppKit

let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1024,pixelsHigh:1024,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:image)
func color(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat) -> NSColor {
    NSColor(srgbRed:r,green:g,blue:b,alpha:1)
}
let tile = NSBezierPath(roundedRect:NSRect(x:96,y:96,width:832,height:832),xRadius:194,yRadius:194)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
shadow.shadowOffset = NSSize(width:0,height:-16)
shadow.shadowBlurRadius = 26
shadow.set()
NSColor.black.setFill()
tile.fill()
NSGraphicsContext.restoreGraphicsState()
NSGradient(starting:color(0.04,0.08,0.14),ending:color(0.10,0.23,0.28))!.draw(in:tile,angle:55)
let center = NSPoint(x:512,y:512)
for (index,tint) in [color(0.20,0.92,0.76),color(0.28,0.65,1),color(1,0.65,0.25)].enumerated() {
    let radius = CGFloat(292-index*84)
    let path = NSBezierPath()
    path.appendArc(withCenter:center,radius:radius,startAngle:90,endAngle:CGFloat(375-index*36),clockwise:false)
    path.lineWidth = 60
    path.lineCapStyle = .round
    tint.setStroke()
    path.stroke()
}
NSColor.white.setFill()
NSBezierPath(ovalIn:NSRect(x:466,y:466,width:92,height:92)).fill()
try image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
