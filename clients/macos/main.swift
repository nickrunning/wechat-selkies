import Cocoa
import WebKit

func run(_ path:String,_ args:[String]) -> String? {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath:path)
    p.arguments = args
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return p.terminationStatus == 0 ? String(decoding:data,as:UTF8.self) : nil
}

final class ButtonCover:NSView {
    override func mouseDown(with event:NSEvent) {}
    override func mouseUp(with event:NSEvent) {}
    override func mouseDragged(with event:NSEvent) {}
    override func rightMouseDown(with event:NSEvent) {}
}
final class SidebarAvatar:NSImageView {
    var onClick:(()->Void)?
    override func mouseDown(with event:NSEvent) {
        let p=convert(event.locationInWindow,from:nil)
        if p.y<=36 && (12...49).contains(p.x) {onClick?()}
        else {window?.performDrag(with:event)}
    }
}
final class DragStrip:NSView {
    override func mouseDown(with event:NSEvent) {
        if event.clickCount == 2 {window?.zoom(nil)}
        else {window?.performDrag(with:event)}
    }
}

class Client:NSObject,NSApplicationDelegate,WKNavigationDelegate,WKUIDelegate, NSWindowDelegate {
    var cards = [String:Card]()
    let cover = ButtonCover()
    let dragStrip = DragStrip()
    var lights=[NSButton]()
    let avatar=SidebarAvatar()
    var fetchingAvatar=false
    func refreshAvatar() {
        guard !fetchingAvatar, currentMode=="main", !web.isHidden, !window.isMiniaturized else {return}
        fetchingAvatar=true
        web.evaluateJavaScript("""
        (() => {
            const video=document.querySelector('#videoStream');
            if (!video || video.readyState<2 || video.videoWidth!==innerWidth || video.videoHeight!==innerHeight) return null;
            const c=document.createElement('canvas'); c.width=36; c.height=36;
            c.getContext('2d').drawImage(video,13,45,36,36,0,0,36,36);
            return c.toDataURL().split(',')[1];
        })()
        """){[weak self] value,_ in
            guard let self else {return}
            self.fetchingAvatar=false
            guard let str=value as? String,let data=Data(base64Encoded:str),let image=NSImage(data:data) else {return}
            self.avatar.image=image
        }
    }
    func chrome() {
        guard let view=window.contentView else {return}
        let active=currentMode=="main" && !window.styleMask.contains(.fullScreen)
        for (i,kind) in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton].enumerated() {
            window.standardWindowButton(kind)?.isHidden=active
            lights[i].isHidden = !active
            lights[i].setFrameOrigin(NSPoint(x:5+18*CGFloat(i),y:view.bounds.height-21))
        }
        dragStrip.isHidden = !active
        dragStrip.frame=NSMakeRect(61,view.bounds.height-9,view.bounds.width-61,9)
        avatar.isHidden = !active
        avatar.frame=NSMakeRect(0,view.bounds.height-67,61,67)
    }
    func windowDidEnterFullScreen(_ notification:Notification) {layout()}
    func windowDidExitFullScreen(_ notification:Notification) {layout()}
    var settings:ConnectionSettings?
    var tunnel:Process?
    var tunnelInput:Pipe?
    var desktopPort=19300
    var currentMode = ""
    var detached = true
    var queue = ""
    func send(_ message:String) {
        try? input?.fileHandleForWriting.write(contentsOf:Data((message+"\n").utf8))
    }
    var cardOption:NSMenuItem?
    func fallback() {
        guard detached,let item=cardOption else {return}
        toggleCards(item)
    }
    @objc func toggleCards(_ item:NSMenuItem) {
        detached.toggle()
        item.state = detached ? .on : .off
        send(detached ? "detach 1" : "detach 0")
    }
    // Only the Linux main window has a redundant 32-point title strip.
    var topInset: CGFloat { currentMode == "main" ? 32 : 0 }
    func windowDidResize(_ note:Notification) {
        guard normalFrame == nil, let v=window.contentView else {return}
        send("size \(Int(v.bounds.width)) \(Int(v.bounds.height + topInset))")
        layout()
    }
    func layout() {
        guard let v=window.contentView else {return}
        chrome()
        let size=v.bounds.size
        cover.frame=NSMakeRect(size.width-(currentMode=="login" ? 38:132),size.height-34,currentMode=="login" ? 38:132,34)
        cover.isHidden = currentMode != "login"
        if normalFrame != nil {return}
        let extra=cards.values.reduce(0){$0+$1.w}
        let h=max(size.height+topInset,CGFloat(cards.values.map{$0.h}.max() ?? 0))
        web.frame=NSMakeRect(0,size.height+topInset-h,size.width+CGFloat(extra),h)
    }
    func update(_ line:String) {
        let fields=line.split(separator:" ")
        guard let kind=fields.first else {return}
        var keep=Set<String>()
        for field in fields.dropFirst() {
            let parts=field.split(separator:",")
            guard parts.count==5,let x=Int(parts[1]),let w=Int(parts[2]),let h=Int(parts[3]) else {continue}
            let id=String(parts[0])
            keep.insert(id)
            if let c=cards[id],c.w==w,c.h==h {c.left=x;continue}
            cards[id]?.dispose()
            cards[id]=Card(self,id,x,w,h,parts[4]=="1",parts[4]=="2")
            if parts[4]=="3" {cards[id]?.panel.title="设置"}
        }
        for id in Array(cards.keys) where !keep.contains(id) {cards.removeValue(forKey:id)?.dispose()}
        currentMode=String(kind)
        let unified=currentMode=="main"
        if unified != window.styleMask.contains(.fullSizeContentView) {
            let outer=window.frame
            window.titleVisibility=unified ? .hidden:.visible
            window.titlebarAppearsTransparent=unified
            window.titlebarSeparatorStyle = .none
            if unified {window.styleMask.insert(.fullSizeContentView)}
            else {window.styleMask.remove(.fullSizeContentView)}
            window.setFrame(outer,display:true)
        }
        show(currentMode)
        layout()
        if normalFrame == nil, let view=window.contentView {
            send("size \(Int(view.bounds.width)) \(Int(view.bounds.height+topInset))")
        }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        return true
    }

    let window = NSWindow(contentRect:NSMakeRect(0,0,1120,760), styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
    let web = WKWebView()
    let label = NSTextField(labelWithString:"")
    var observer: Process?
    var input: Pipe?
    var normalFrame: NSRect?
    var busy = false
    var password = ""
    func applicationDidFinishLaunching(_ notification:Notification) {
        let menu = NSMenu()
        let file = NSMenu()
        menu.addItem(withTitle:"微信",action:nil,keyEquivalent:"").submenu = file
        file.addItem(withTitle:"设置…",action:#selector(chooseNAS),keyEquivalent:",").target = self
        file.addItem(.separator())
        file.addItem(withTitle:"隐藏窗口",action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        file.addItem(withTitle:"退出客户端",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        setupConnections(menu)
        let options=NSMenu(title:"窗口")
        menu.addItem(withTitle:"窗口",action:nil,keyEquivalent:"").submenu=options
        options.addItem(withTitle:"最小化",action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m")
        options.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let toggle=options.addItem(withTitle:"独立显示微信窗口",action:#selector(toggleCards(_:)),keyEquivalent:"")
        cardOption=toggle
        toggle.target=self
        toggle.state = .on
        NSApp.windowsMenu=options
        let edit = NSMenu(title:"编辑")
        menu.addItem(withTitle:"编辑",action:nil,keyEquivalent:"").submenu = edit
        for (title,key,action) in [("剪切","x","cut:"),("复制","c","copy:"),("粘贴","v","paste:"),("全选","a","selectAll:")] {
            edit.addItem(withTitle:title,action:Selector(action),keyEquivalent:key)
        }
        NSApp.mainMenu = menu
        window.title = "微信"
        window.minSize = NSMakeSize(720,500)
        window.center()
        window.setFrameUsingName("WeChatWindow")
        let drop=FileDrop(frame:window.contentView!.bounds)
        drop.client=self
        drop.autoresizingMask=[.width,.height]
        window.contentView?.clipsToBounds = true
        let view = window.contentView!
        label.font = .systemFont(ofSize:17,weight:.medium)
        label.textColor = .secondaryLabelColor
        label.alignment = .center
        web.configuration.userContentController.addUserScript(WKUserScript(source:"""
        Object.defineProperty(window, 'devicePixelRatio', {get: () => 1});
        document.addEventListener('DOMContentLoaded', () => {
            const style = document.createElement('style');
            style.textContent = '.toggle-handle, aside.sidebar {display:none!important;pointer-events:none!important}';
            document.head.appendChild(style);
        });
        """,injectionTime:.atDocumentStart,forMainFrameOnly:true))
        let cursor=Cursor()
        cursor.client=self
        NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak cursor] event in
            if event.window === cursor?.client?.window,
               (event.keyCode==9 && event.modifierFlags.contains(.command)) || event.keyCode==36 {
                cursor?.refresh(layout:true)
            }
            return event
        }
        web.configuration.userContentController.add(cursor,name:"cursor")
        if let url = Bundle.main.url(forResource:"ime", withExtension:"js"),
           let script = try? String(contentsOf:url, encoding:.utf8) {
            web.configuration.userContentController.addUserScript(WKUserScript(
                source:script,injectionTime:.atDocumentEnd,forMainFrameOnly:true))
        }
        web.navigationDelegate = self
        web.uiDelegate = self
        for v in [label as NSView,web] {
            v.frame = view.bounds
            v.autoresizingMask = [.width,.height]
            view.addSubview(v)
        }
        view.addSubview(drop)
        cover.wantsLayer=true
        cover.layer?.backgroundColor=NSColor(srgbRed:0.878,green:0.878,blue:0.878,alpha:1).cgColor
        cover.isHidden=true
        view.addSubview(cover)
        avatar.onClick={ [weak self] in self?.send("avatar open") }
        avatar.wantsLayer=true
        avatar.layer?.backgroundColor=NSColor(srgbRed:0.878,green:0.878,blue:0.878,alpha:1).cgColor
        avatar.imageAlignment = .alignBottom
        avatar.imageScaling = .scaleNone
        avatar.isHidden=true
        view.addSubview(avatar)
        dragStrip.isHidden=true
        view.addSubview(dragStrip)
        for (kind,action) in [(NSWindow.ButtonType.closeButton,#selector(NSWindow.performClose(_:))),(.miniaturizeButton,#selector(NSWindow.performMiniaturize(_:))),(.zoomButton,#selector(NSWindow.toggleFullScreen(_:)))] {
            let light=NSWindow.standardWindowButton(kind,for:window.styleMask)!
            light.target=window
            light.action=action
            light.isHidden=true
            view.addSubview(light)
            lights.append(light)
        }
        Timer.scheduledTimer(withTimeInterval:1,repeats:true){[weak self] _ in self?.refreshAvatar()}
        window.delegate=self
        installExport()
        Timer.scheduledTimer(withTimeInterval:0.1,repeats:true){[weak self] _ in
            self?.cards.values.forEach{$0.refresh()}
        }
        label.frame = NSMakeRect(0,view.bounds.midY-14,view.bounds.width,28)
        label.autoresizingMask = [.width,.minYMargin,.maxYMargin]
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        connect()
    }
    func fail() {
        web.isHidden = true
        cover.isHidden=true
        label.stringValue = "远程连接失败，请按 ⌘, 检查连接设置"
    }
    @objc func connect() {
        guard !busy else {return}
        busy = true
        cover.isHidden=true
        cards.values.forEach{$0.dispose()}
        cards.removeAll()
        if normalFrame == nil {web.frame=window.contentView!.bounds}
        input?.fileHandleForWriting.closeFile()
        observer = nil
        web.isHidden = true
        web.stopLoading()
        tunnelInput?.fileHandleForWriting.closeFile()
        tunnel=nil
        tunnelInput=nil
        window.title="微信 · 远程"
        if Backend.address.isEmpty {
            busy=false
            label.stringValue="请按 ⌘, 配置远程微信"
            chooseNAS()
            return
        }
        label.stringValue="正在连接远程微信  " + Backend.address
        connectNAS()
    }
    func webView(_ webView:WKWebView,didReceive challenge:URLAuthenticationChallenge,completionHandler:@escaping (URLSession.AuthChallengeDisposition,URLCredential?)->Void) {
        let s = challenge.protectionSpace
        guard s.host == "127.0.0.1", s.port == desktopPort, s.authenticationMethod == NSURLAuthenticationMethodHTTPBasic, challenge.previousFailureCount == 0 else {
            completionHandler(.cancelAuthenticationChallenge,nil); return
        }
        completionHandler(.useCredential,URLCredential(user:Backend.username,password:password,persistence:.forSession))
    }
    func webView(_ w:WKWebView,didFinish navigation:WKNavigation!) {
        func preferFinderDrop(_ v:NSView) {
            v.unregisterDraggedTypes()
            v.subviews.forEach(preferFinderDrop)
        }
        preferFinderDrop(web)
        let p = Process(), output = Pipe(), control = Pipe()
        p.executableURL = URL(fileURLWithPath:Backend.executable)
        p.arguments = Backend.prefix+["windows",String(Int(web.bounds.width)),String(Int(web.bounds.height))]
        p.standardInput = control
        p.standardOutput = output
        input = control
        observer = p
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            let chunk = String(decoding:data,as:UTF8.self)
            DispatchQueue.main.async {
                guard self.observer === p else {return}
                self.queue += chunk
                while let i=self.queue.firstIndex(of:"\n") {
                    let line=String(self.queue[..<i])
                    self.queue.removeSubrange(...i)
                    self.update(line)
                }
            }
        }
        p.terminationHandler = { task in
            DispatchQueue.main.async { if self.observer === task { self.fail() } }
        }
        queue=""
        do { try p.run(); if !detached {send("detach 0")} } catch { fail() }
    }
    func show(_ mode:String) {
        if mode == "waiting" {
            let session = observer
            DispatchQueue.main.asyncAfter(deadline:.now()+1) { [weak self] in
                guard let self, self.currentMode=="waiting", self.observer === session,
                      self.tunnel?.isRunning == true else {return}
                let wake = Process()
                wake.executableURL = URL(fileURLWithPath:Backend.executable)
                wake.arguments = Backend.prefix+["wake", String(self.desktopPort)]
                try? wake.run()
            }
            label.stringValue = "正在等待微信窗口…  ⌘R 重新连接"
            web.isHidden = true
            return
        }
        if mode == "login", normalFrame == nil, !window.styleMask.contains(.fullScreen) {
            normalFrame = window.frame
            web.autoresizingMask = [.minXMargin,.maxXMargin,.minYMargin,.maxYMargin]
            window.minSize = .zero
            window.styleMask.remove(.resizable)
            window.setContentSize(NSMakeSize(280,380))
            window.center()
            web.setFrameOrigin(NSMakePoint(-floor((web.frame.width-280)/2),-floor((web.frame.height-380)/2)))
        } else if mode != "login", let frame = normalFrame {
            window.styleMask.insert(.resizable)
            window.minSize = NSMakeSize(720,500)
            window.setFrame(frame,display:true)
            web.frame = window.contentView!.bounds
            web.autoresizingMask = [.width,.height]
            normalFrame = nil
        }
        web.isHidden = false
        window.makeFirstResponder(web)
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {
        NSApp.terminate(nil)
        return false
    }
    func applicationWillTerminate(_ note:Notification) {
        tunnelInput?.fileHandleForWriting.closeFile()
        cards.values.forEach{$0.dispose()}
        if normalFrame == nil { window.saveFrame(usingName:"WeChatWindow") }
        input?.fileHandleForWriting.closeFile()
    }
    func webView(_ w:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){fail()}
    func webView(_ w:WKWebView,didFail navigation:WKNavigation!,withError error:Error){fail()}
    func webView(_ w:WKWebView,runOpenPanelWith parameters:WKOpenPanelParameters,initiatedByFrame frame:WKFrameInfo, completionHandler:@escaping ([URL]?)->Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.beginSheetModal(for:window){ completionHandler($0 == .OK ? panel.urls : nil) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
}
let app = NSApplication.shared
let client = Client()
app.delegate = client
app.setActivationPolicy(.regular)
app.run()
