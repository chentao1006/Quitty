import AppKit
import Foundation
let icon = NSImage(contentsOfFile: CommandLine.arguments[1])!
let output = CommandLine.arguments[2]
let width = 1200, height = 630
let image = NSImage(size: NSSize(width: width, height: height))
image.lockFocus()
let bounds = NSRect(x: 0, y: 0, width: width, height: height)
let start = NSColor(calibratedRed: 0.96, green: 0.96, blue: 1, alpha: 1)
let end = NSColor(calibratedRed: 0.84, green: 0.86, blue: 0.99, alpha: 1)
NSGradient(starting: start, ending: end)!.draw(in: bounds, angle: 20)
NSColor(calibratedWhite: 1, alpha: 0.65).setFill()
NSBezierPath(roundedRect: NSRect(x: 815, y: 120, width: 312, height: 390), xRadius: 48, yRadius: 48).fill()
icon.draw(in: NSRect(x: 849, y: 206, width: 244, height: 244), from: .zero, operation: .sourceOver, fraction: 1)
let ink = NSColor(calibratedRed: 0.13, green: 0.16, blue: 0.29, alpha: 1)
func draw(_ text: String, at p: NSPoint, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
    (text as NSString).draw(at: p, withAttributes: [.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color])
}
draw("QUITTY",at:NSPoint(x:72,y:496),size:31,weight:.bold,color:NSColor(calibratedRed:0.25,green:0.30,blue:0.69,alpha:1))
draw("Close the last window.",at:NSPoint(x:70,y:374),size:64,weight:.bold,color:ink)
draw("Quit the app.",at:NSPoint(x:70,y:291),size:64,weight:.bold,color:ink)
draw("Free, open-source macOS menu bar utility",at:NSPoint(x:72,y:195),size:29,weight:.medium,color:ink)
draw("quitty.ct106.com",at:NSPoint(x:72,y:95),size:26,weight:.semibold,color:NSColor(calibratedRed:0.25,green:0.30,blue:0.69,alpha:1))
image.unlockFocus()
let bitmap = NSBitmapImageRep(data:image.tiffRepresentation!)!
try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:output))
