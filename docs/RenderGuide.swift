// Run from the project root with swift docs/RenderGuide.swift.
// The four screenshots stay intact. The guide places their system controls
// in the left column and draws a blue outline around the dictation button.
import AppKit

let rows = [
    ("1-ready", "Ready", "Tap the blue waveform to start.\nIn hold mode, keep your finger down."),
    ("2-recording", "Recording", "Speak now. Tap the square to stop,\nor release your finger in hold mode."),
    ("3-processing", "Processing", "TypeWhisper is starting or finishing.\nWait for the square before speaking."),
    ("4-error", "Error", "Open the add-on settings for details.\nIf TypeWhisper is busy, try again shortly.")
]
let w = 1376, h = 898
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                              samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                              bytesPerRow: 0, bitsPerPixel: 0)!
let context = NSGraphicsContext(bitmapImageRep: bitmap)!
NSGraphicsContext.current = context
func rect(_ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSRect {
    NSRect(x:x, y:CGFloat(h)-top-height, width:width, height:height)
}
func rgb(_ n: Int) -> NSColor {
    NSColor(srgbRed:CGFloat(n >> 16)/255, green:CGFloat((n >> 8) & 255)/255, blue:CGFloat(n & 255)/255, alpha:1)
}
func label(_ str: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight, _ color: Int) {
    let a: [NSAttributedString.Key: Any] = [.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:rgb(color)]
    let s = str as NSString
    let extent = s.size(withAttributes:a)
    precondition(x+extent.width <= CGFloat(w)-46, "Line too wide: " + str)
    s.draw(at: NSPoint(x:x,y:CGFloat(h)-y-extent.height),withAttributes:a)
}
func line(_ top: CGFloat) {
    rgb(0xd5dee8).setFill()
    rect(60,top,1256,1.5).fill()
}
rgb(0xf8fafc).setFill()
rect(0,0,CGFloat(w),CGFloat(h)).fill()
label("Dictation Button Plug-in",60,40,47,.bold,0x101c2c)
label("For TypeWhisper on MacBook Pro models with a Touch Bar",62,109,27,.regular,0x41536d)
for (i,row) in rows.enumerated() {
    let top = CGFloat(176+i*155)
    line(top)
    let file = "docs/frames/" + row.0 + ".png"
    let img = NSImage(contentsOfFile:file)!
    img.size = NSSize(width:2008,height:60)
    let y = top+47
    let bar = rect(60,y-10,626,80)
    NSColor.black.setFill()
    NSBezierPath(roundedRect:bar,xRadius:19,yRadius:19).fill()
    img.draw(in:rect(70,y,606,60),from:NSRect(x:1402,y:0,width:606,height:60),operation:.sourceOver,fraction:1)
    let focus = NSBezierPath(roundedRect:rect(100,y-3,147,66),xRadius:11,yRadius:11)
    rgb(0x43b5ff).setStroke()
    focus.lineWidth = 3.5
    focus.stroke()
    label(row.1,744,top+19,32,.bold,0x101c2c)
    for (n,part) in row.2.split(separator:"\n").enumerated(){
        label(String(part),744,top+65+CGFloat(n*33),26,.regular,0x34465d)
    }
}
line(796)
label("TypeWhisper  →  Settings  →  Dictation Button Plug-in",60,830,23,.medium,0x265d96)
label("Jakub Adamus   ·   1.0.0",1042,830,23,.medium,0x485a70)
NSGraphicsContext.current = nil
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"docs/button-states.png"))
