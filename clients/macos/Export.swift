import Cocoa
import UniformTypeIdentifiers


private final class Attachment:NSFilePromiseProvider,NSFilePromiseProviderDelegate {
    let path:String
    let name:String
    init(path:String) {
        self.path=path
        let url=URL(fileURLWithPath:path)
        name=url.lastPathComponent
        super.init()
        fileType=(UTType(filenameExtension:url.pathExtension) ?? .data).identifier
        delegate=self
    }
    required init?(coder:NSCoder) {fatalError()}
    func filePromiseProvider(_ provider:NSFilePromiseProvider,fileNameForType type:String)->String {name}
    func filePromiseProvider(_ provider:NSFilePromiseProvider,writePromiseTo url:URL,completionHandler done:@escaping (Error?)->Void) {
        let remote=path
        DispatchQueue.global(qos:.userInitiated).async {
            let temp=url.deletingLastPathComponent().appendingPathComponent("."+UUID().uuidString)
            defer {try? FileManager.default.removeItem(at:temp)}
            do {
                try Data().write(to:temp,options:.withoutOverwriting)
                let file=try FileHandle(forWritingTo:temp)
                let proc=Process()
                proc.executableURL=URL(fileURLWithPath:Backend.executable)
                proc.arguments=Backend.prefix+["download",remote]
                proc.standardOutput=file
                proc.standardError=FileHandle.nullDevice
                try proc.run()
                proc.waitUntilExit()
                try file.close()
                guard proc.terminationStatus==0 else {throw CocoaError(.fileReadUnknown)}
                try FileManager.default.moveItem(at:temp,to:url)
                done(nil)
            } catch {done(error)}
        }
    }
}

extension Client:NSDraggingSource {
    func draggingSession(_ session:NSDraggingSession,sourceOperationMaskFor context:NSDraggingContext)->NSDragOperation {
        context == .outsideApplication ? .copy:[]
    }
    func installExport() {
        var start:NSPoint?
        var token=UUID()
        var requested=false
        var path:String?
        NSEvent.addLocalMonitorForEvents(matching:[.leftMouseDown,.leftMouseDragged,.leftMouseUp]) { [weak self] event in
            guard let self, event.window===self.window, self.currentMode=="main" else {return event}
            let p=event.locationInWindow
            if event.type != .leftMouseDragged {
                token=UUID(); requested=false; path=nil
                start=event.type == .leftMouseDown && p.x>300 ? p:nil
                return event
            }
            guard let origin=start,let view=self.window.contentView else {return event}
            if !requested && hypot(p.x-origin.x,p.y-origin.y)>6 {
                requested=true
                let id=token
                DispatchQueue.global(qos:.userInitiated).async {
                    let result=run(Backend.executable,Backend.prefix+["export"])
                    DispatchQueue.main.async {
                        if token==id {path=result?.split(separator:"\n").first.map(String.init)}
                    }
                }
            }
            guard let path, !view.bounds.insetBy(dx:12,dy:12).contains(p) else {return event}
            start=nil
            self.send("export finish")
            let item=NSDraggingItem(pasteboardWriter:Attachment(path:path))
            let icon=NSWorkspace.shared.icon(for:UTType(filenameExtension:(path as NSString).pathExtension) ?? .data)
            item.setDraggingFrame(NSMakeRect(p.x-20,p.y-20,40,40),contents:icon)
            view.beginDraggingSession(with:[item],event:event,source:self)
            return nil
        }
    }
}
