import Cocoa
import WebKit
import ScreenCaptureKit

final class Cursor: NSObject, WKScriptMessageHandler {
    weak var client: Client?
    private var remaining=0
    private var running=false
    private var settlingUntil=0.0
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage) {
        guard message.frameInfo.isMainFrame else {return}
        refresh(layout:message.body as? String == "resize")
    }
    func refresh(layout:Bool) {
        guard #available(macOS 14.4,*) else {return}
        if layout {
            settlingUntil=ProcessInfo.processInfo.systemUptime+1.35
        }
        remaining=10
        guard !running else {return}
        running=true
        Task { @MainActor in
            defer {running=false}
            guard let client, let content=try? await SCShareableContent.currentProcess,
                  let own=content.windows.first(where: {Int($0.windowID)==client.window.windowNumber}) else {return}
            let filter=SCContentFilter(desktopIndependentWindow:own)
            while remaining>0 && client.currentMode=="main" && client.window.isKeyWindow {
                try? await Task.sleep(nanoseconds:55_000_000)
                let elapsed=ProcessInfo.processInfo.systemUptime-settlingUntil
                if elapsed < -0.95 {continue}
                if elapsed >= 0 {remaining-=1}
                let size=client.window.frame.size
                let rect=CGRect(x:300,y:size.height-300,width:size.width-320,height:254)
                guard rect.width>0 else {return}
                let cfg=SCStreamConfiguration()
                cfg.sourceRect=rect
                cfg.width=Int(rect.width)
                cfg.height=Int(rect.height)
                cfg.showsCursor=false
                cfg.ignoreShadowsSingleWindow=true
                guard let img=try? await SCScreenshotManager.captureImage(contentFilter:filter,configuration:cfg),
                      size==client.window.frame.size, let point=Self.caret(img) else {continue}
                let x=Int(point.x+rect.minX),y=Int(point.y+rect.minY+client.topInset)
                _ = try? await client.web.evaluateJavaScript("window.positionCandidate?.(\(x),\(y))")
                (client.window.firstResponder as? NSView)?.inputContext?.invalidateCharacterCoordinates()
                NSTextInputContext.current?.invalidateCharacterCoordinates()
                if remaining<5 {break}
            }
        }
    }
    private static func caret(_ image:CGImage)->CGPoint? {
        let w=image.width,h=image.height
        guard let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let p=ctx.data?.assumingMemoryBound(to:UInt8.self) else {return nil}
        ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        func green(_ i:Int)->Bool {
            let g=Int(p[i+1])
            return g>110 && g-Int(p[i])>36 && g-Int(p[i+2])>10
        }
        for y in stride(from:h-2,through:13,by:-1) {
            for x in 5..<(w-5) {
                let i=(y*w+x)*4
                if !green(i) || green(i+4*w) {continue}
                var n=1
                while n<=y && n<=27 && green(i-n*w*4) {n+=1}
                let middle=i-8*w*4
                if n>=13 && n<=27 && !green(middle-20) && !green(middle+20) {
                    return CGPoint(x:x,y:y+1)
                }
            }
        }
        return nil
    }
}
