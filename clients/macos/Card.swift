import Cocoa
import WebKit

final class Card: NSView, NSWindowDelegate {
    let panel: NSWindow
    let id: String
    unowned let client: Client
    var left: Int
    let w:Int, h:Int
    private var frameImage: CGImage?
    private var stream: Process?
    private var lifetime: Pipe?
    private var lastFrame = Date()
    private var disposed = false
    let moments:Bool
    let dialog:Bool
    var holding=false
    var scroll:CGFloat=0
    init(_ client:Client,_ id:String,_ x:Int,_ w:Int,_ h:Int,_ moments:Bool,_ dialog:Bool) {
        self.dialog=dialog
        self.moments=moments
        self.client=client
        self.id=id
        self.left=x
        self.w=w
        self.h=h
        let bounds=NSMakeRect(0,0,CGFloat(w),CGFloat(h))
        panel=NSWindow(contentRect:bounds,styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        super.init(frame:bounds)
        wantsLayer = true
        panel.title=moments ? "朋友圈" : "微信"
        panel.isReleasedWhenClosed=false
        panel.delegate=self
        panel.contentView=self
        panel.contentAspectRatio=bounds.size
        panel.center()
        panel.makeFirstResponder(self)
    }
    required init?(coder:NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override var acceptsFirstResponder:Bool {true}
    override var isFlipped:Bool {true}
    func windowShouldClose(_ sender:NSWindow)->Bool {
        client.send("close "+id)
        return false
    }
    func windowDidBecomeKey(_ notification:Notification) { client.send("focus "+id) }
    func pointer(_ event:NSEvent,_ op:String,_ button:Int) {
        let p=convert(event.locationInWindow,from:nil)
        let x=p.x*CGFloat(w)/bounds.width, y=p.y*CGFloat(h)/bounds.height
        if op=="down" {
            if !dialog && y<40 && x>CGFloat(w)-(moments ? 100:132) {return}
            holding=true
        }
        if op=="up" || op=="drag" {
            guard holding else {return}
            if op=="up" {holding=false}
        }
        client.send("\(op) \(id) \(Int(p.x*CGFloat(w)/bounds.width)) \(Int(p.y*CGFloat(h)/bounds.height)) \(button)")
    }
    override func mouseDown(with event:NSEvent) {pointer(event,"down",1)}
    override func mouseUp(with event:NSEvent) {pointer(event,"up",1)}
    override func mouseDragged(with event:NSEvent) {pointer(event,"drag",1)}
    override func rightMouseDown(with event:NSEvent) {pointer(event,"down",3)}
    override func rightMouseUp(with event:NSEvent) {pointer(event,"up",3)}
    override func scrollWheel(with event:NSEvent) {
        scroll += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1:24)
        scroll=min(72,max(-72,scroll))
        while abs(scroll)>=24 {
            pointer(event,"scroll",scroll>0 ? 4:5)
            scroll += scroll>0 ? -24:24
        }
    }
    override func keyDown(with event:NSEvent) {client.web.keyDown(with:event)}
    override func keyUp(with event:NSEvent) {client.web.keyUp(with:event)}
    override func draw(_ dirtyRect:NSRect) {
        guard let frameImage else {return}
        let picture=NSImage(cgImage:frameImage,size:NSMakeSize(CGFloat(w),CGFloat(h)))
        picture.draw(in:bounds,from:.zero,operation:.copy,fraction:1,respectFlipped:true,hints:nil)
        if dialog {return}
        let width=CGFloat(moments ? 100:132)
        let patch=NSMakeRect(bounds.width*(1-width/CGFloat(w)),0,bounds.width*width/CGFloat(w),bounds.height*40/CGFloat(h))
        picture.draw(in:patch,from:NSMakeRect(CGFloat(w)-width,CGFloat(h-41),width,1),operation:.copy,fraction:1,respectFlipped:true,hints:nil)
    }
    func refresh() {
        guard !disposed else {return}
        if stream != nil {
            if Date().timeIntervalSince(lastFrame)>5 {client.fallback()}
            return
        }
        let proc=Process(), pipe=Pipe()
        proc.executableURL=URL(fileURLWithPath:Backend.executable)
        proc.arguments=Backend.prefix+["video",id,moments ? "30":"24"]
        lifetime=Pipe()
        proc.standardInput=lifetime
        proc.standardOutput=pipe
        proc.standardError=FileHandle.nullDevice
        stream=proc
        lastFrame=Date()
        do {try proc.run()} catch {client.fallback();return}
        let reader=pipe.fileHandleForReading
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            defer {reader.closeFile()}
            let end=Data([0xff,0xd9])
            var bytes=Data()
            while proc.isRunning {
                let chunk=reader.availableData
                if chunk.isEmpty {break}
                let offset=max(0,bytes.count-1)
                bytes.append(chunk)
                guard let marker=bytes.range(of:end,in:offset..<bytes.count) else {
                    if bytes.count>16000000 {break}
                    continue
                }
                let data=Data(bytes[..<marker.upperBound])
                bytes=Data(bytes[marker.upperBound...])
                guard let provider=CGDataProvider(data:data as CFData),
                      let frame=CGImage(jpegDataProviderSource:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else {continue}
                DispatchQueue.main.sync {
                    guard let self, !self.disposed else {return}
                    self.lastFrame=Date()
                    let first=self.frameImage==nil
                    self.frameImage=frame
                    self.needsDisplay=true
                    if first {self.panel.makeKeyAndOrderFront(nil)}
                }
            }
        }
    }
    func dispose() {
        disposed=true
        lifetime?.fileHandleForWriting.closeFile()
        panel.delegate=nil
        panel.orderOut(nil)
        panel.contentView=nil
    }
}
