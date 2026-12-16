import Cocoa

final class FileDrop:NSView {
    weak var client: Client?
    private var copying=false
    override init(frame:NSRect) {
        super.init(frame:frame)
        registerForDraggedTypes([.fileURL])
        wantsLayer=true
    }
    required init?(coder:NSCoder) {fatalError()}
    override func hitTest(_ point:NSPoint)->NSView? {
        guard NSEvent.pressedMouseButtons != 0,
              NSPasteboard(name:.drag).types?.contains(.fileURL)==true else { return nil }
        return super.hitTest(point)
    }
    private func files(_ board:NSPasteboard)->[URL] {
        board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
    }
    private func valid(_ sender:NSDraggingInfo)->Bool {
        guard !copying,let client,client.currentMode=="main",!client.web.isHidden else{return false}
        let p=convert(sender.draggingLocation,from:nil)
        return bounds.contains(p) && p.x>61 && p.y<bounds.height-10 && !files(sender.draggingPasteboard).isEmpty
    }
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation {draggingUpdated(sender)}
    override func draggingUpdated(_ sender:NSDraggingInfo)->NSDragOperation {
        let ok=valid(sender)
        layer?.borderColor=NSColor.systemGreen.cgColor
        layer?.borderWidth=ok ? 3:0
        return ok ? .copy:[]
    }
    override func draggingExited(_ sender:NSDraggingInfo?) {layer?.borderWidth=0}
    override func prepareForDragOperation(_ sender:NSDraggingInfo)->Bool {valid(sender)}
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        layer?.borderWidth=0
        guard valid(sender),let client else {return false}
        let p=convert(sender.draggingLocation,from:nil)
        let urls=files(sender.draggingPasteboard)
        return transfer(urls,Int(p.x),Int(bounds.height-p.y+client.topInset))
    }
    func transfer(_ urls:[URL],_ x:Int,_ y:Int)->Bool {
        guard !copying,!urls.isEmpty,let window else {return false}
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
        copying=true
        let size=bounds.size
        let helper=Backend.executable
        let host=Backend.prefix
        let dir="/tmp/mac-drop-"+UUID().uuidString
        let banner=NSTextField(labelWithString:"  正在准备 \(urls.count) 个附件…  ")
        banner.drawsBackground=true
        banner.backgroundColor = .windowBackgroundColor
        banner.sizeToFit()
        banner.setFrameOrigin(NSPoint(x:bounds.midX-banner.frame.width/2,y:18))
        addSubview(banner)
        DispatchQueue.global(qos:.userInitiated).async {
            var success=false
            var offered=false
            defer {
                if !offered {_ = run(helper,host+["remove",dir])}
                let completed=success
                DispatchQueue.main.async {
                    self.copying=false
                    banner.removeFromSuperview()
                    if !completed {
                        let alert=NSAlert()
                        alert.messageText="未能确认附件已放入微信"
                        alert.informativeText="请检查聊天输入框。支持本地图片和普通文件，文件夹请先压缩。"
                        alert.beginSheetModal(for:window)
                    }
                }
            }
                  guard run(helper,host+["mkdir",dir]) != nil else {return}
            var paths=[String]()
            for (i,url) in urls.enumerated() {
                let access=url.startAccessingSecurityScopedResource()
                defer {if access {url.stopAccessingSecurityScopedResource()}}
                let folder=dir+"/\(i)"
                guard (try? url.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile)==true,
                      run(helper,host+["mkdir",folder]) != nil,
                      run(helper,host+["upload",url.path,folder]) != nil else {return}
                paths.append(folder+"/"+url.lastPathComponent)
            }
            guard DispatchQueue.main.sync(execute:{window.isKeyWindow && self.bounds.size==size && self.client?.currentMode=="main" && self.client?.web.isHidden==false}) else {return}
            offered=true
            success=run(helper,host+["drop",String(x),String(y)]+paths) != nil
        }
        return true
    }
}
