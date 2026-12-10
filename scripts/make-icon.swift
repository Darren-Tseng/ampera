import AppKit

// 以程式繪製 Ampera App Icon：藍綠漸層方塊 + 白色電池 + 閃電。
// 用法：swiftc make-icon.swift -o make-icon && ./make-icon <output.png>
let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: make-icon <output.png>\n".utf8))
    exit(1)
}
let outputPath = arguments[1]
let canvas: CGFloat = 1024

let image = NSImage(size: NSSize(width: canvas, height: canvas))
image.lockFocus()

NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: canvas, height: canvas).fill()

let outer = NSRect(x: 72, y: 72, width: 880, height: 880)
let cornerRadius: CGFloat = 196
let squircle = NSBezierPath(roundedRect: outer, xRadius: cornerRadius, yRadius: cornerRadius)

// 主漸層
let gradient = NSGradient(colors: [
    NSColor(srgbRed: 0.16, green: 0.43, blue: 0.96, alpha: 1),
    NSColor(srgbRed: 0.02, green: 0.62, blue: 0.66, alpha: 1)
])!
gradient.draw(in: squircle, angle: -58)

// 上方玻璃高光
NSGraphicsContext.current?.saveGraphicsState()
squircle.addClip()
let highlight = NSGradient(colors: [
    NSColor.white.withAlphaComponent(0.30),
    NSColor.white.withAlphaComponent(0.0)
])!
highlight.draw(in: NSRect(x: 72, y: 512, width: 880, height: 440), angle: -90)
NSGraphicsContext.current?.restoreGraphicsState()

// 內邊框
NSColor.white.withAlphaComponent(0.30).setStroke()
let border = NSBezierPath(roundedRect: outer.insetBy(dx: 6, dy: 6),
                          xRadius: cornerRadius - 5,
                          yRadius: cornerRadius - 5)
border.lineWidth = 10
border.stroke()

// 電池本體
NSGraphicsContext.current?.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
shadow.shadowBlurRadius = 26
shadow.shadowOffset = NSSize(width: 0, height: -8)
shadow.set()

let batteryBody = NSRect(x: 258, y: 352, width: 432, height: 314)
let bodyPath = NSBezierPath(roundedRect: batteryBody, xRadius: 52, yRadius: 52)
NSColor.white.withAlphaComponent(0.16).setFill()
bodyPath.fill()
NSColor.white.setStroke()
bodyPath.lineWidth = 32
bodyPath.stroke()
NSGraphicsContext.current?.restoreGraphicsState()

// 電池接點
let terminal = NSRect(x: 690, y: 442, width: 76, height: 134)
let terminalPath = NSBezierPath(roundedRect: terminal, xRadius: 22, yRadius: 22)
NSColor.white.withAlphaComponent(0.92).setFill()
terminalPath.fill()

// 閃電
let bolt = NSBezierPath()
bolt.move(to: NSPoint(x: 532, y: 682))
bolt.line(to: NSPoint(x: 386, y: 520))
bolt.line(to: NSPoint(x: 486, y: 520))
bolt.line(to: NSPoint(x: 428, y: 336))
bolt.line(to: NSPoint(x: 576, y: 548))
bolt.line(to: NSPoint(x: 474, y: 548))
bolt.close()

NSGraphicsContext.current?.saveGraphicsState()
let boltShadow = NSShadow()
boltShadow.shadowColor = NSColor.white.withAlphaComponent(0.55)
boltShadow.shadowBlurRadius = 30
boltShadow.set()
NSColor.white.setFill()
bolt.fill()
NSGraphicsContext.current?.restoreGraphicsState()

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("failed to encode PNG\n".utf8))
    exit(1)
}
try png.write(to: URL(fileURLWithPath: outputPath))
print("wrote \(outputPath)")
