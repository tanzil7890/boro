// Draws Boro's app icon from its vector source into an .iconset, for iconutil.
//
//   swift Scripts/make-icon.swift Resources/icon/boro-icon.svg build/Boro.iconset
//   iconutil -c icns build/Boro.iconset -o Resources/Boro.icns
//
// The source is drawn once, large, by WebKit (which draws its shadow and gradients as a browser
// does), then scaled down to each size the icon needs.
import AppKit
import WebKit

let args = CommandLine.arguments
guard args.count == 3 else { print("usage: swift Scripts/make-icon.swift <icon.svg> <out.iconset>"); exit(1) }
let source = URL(fileURLWithPath: args[1]), out = args[2]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

final class Drawer: NSObject, WKNavigationDelegate {
    var web: WKWebView!
    func start() {
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 1024))
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self
        let page = "<!doctype html><body style='margin:0;background:transparent'><img src='\(source.lastPathComponent)' width='1024' height='1024'>"
        let html = source.deletingLastPathComponent().appendingPathComponent(".make-icon.html")
        try! page.write(to: html, atomically: true, encoding: .utf8)
        web.loadFileURL(html, allowingReadAccessTo: source.deletingLastPathComponent())
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            w.takeSnapshot(with: nil) { image, _ in
                try? FileManager.default.removeItem(at: source.deletingLastPathComponent().appendingPathComponent(".make-icon.html"))
                guard let image, let big = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("The icon could not be drawn."); exit(1) }
                for (px, name) in [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"), (256, "128x128@2x"),
                                   (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x")] {
                    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
                    ctx.cgContext.interpolationQuality = .high
                    ctx.cgContext.draw(big, in: CGRect(x: 0, y: 0, width: px, height: px))
                    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
                }
                print("Wrote \(out)")
                exit(0)
            }
        }
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let drawer = Drawer()
drawer.start()
app.run()
