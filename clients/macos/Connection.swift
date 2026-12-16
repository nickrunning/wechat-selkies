import Cocoa

struct Backend {
    static let prefs=UserDefaults.standard
    static var address:String {prefs.string(forKey:"nasAddress") ?? ""}
    static var username:String {prefs.string(forKey:"remoteUser") ?? "abc"}
    static var executable:String {Bundle.main.path(forResource:"remote",ofType:"py")!}
    static var prefix:[String] {[address,username]}
}

extension Client {
    func setupConnections(_ menu:NSMenu) {
        let choices=NSMenu(title:"连接")
        menu.addItem(withTitle:"连接",action:nil,keyEquivalent:"").submenu=choices
        for (title,selector,key) in [("远程连接设置…",#selector(chooseNAS),""),("重新连接",#selector(connect),"r")] {
            choices.addItem(withTitle:title,action:selector,keyEquivalent:key).target=self
        }
    }
    @objc func chooseNAS() {
        if settings == nil {settings=ConnectionSettings(self)}
        settings?.showWindow(nil)
        settings?.window?.makeKeyAndOrderFront(nil)
    }
    func connectNAS() {
        let proc=Process(),control=Pipe(),out=Pipe()
        proc.executableURL=URL(fileURLWithPath:Backend.executable)
        proc.arguments=Backend.prefix+["proxy"]
        proc.standardInput=control
        proc.standardOutput=out
        let errors=Pipe()
        proc.standardError=errors
        tunnel=proc
        tunnelInput=control
        DispatchQueue.global().async {
            var reply=""
            var reason=""
            do {
                try proc.run()
                reply=String(decoding:out.fileHandleForReading.availableData,as:UTF8.self)
                if reply.isEmpty {reason=String(decoding:errors.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)}
            } catch {reason=error.localizedDescription}
            let info=reason
            let fields=reply.split(whereSeparator:{$0.isWhitespace})
            DispatchQueue.main.async {
                guard self.tunnel===proc else {return}
                self.busy=false
                guard fields.count==2,let port=Int(fields[0]),proc.isRunning else {self.fail();self.label.stringValue+=" "+info;return}
                guard let data=Data(base64Encoded:String(fields[1])),let password=String(data:data,encoding:.utf8) else {self.fail();return}
                self.loadDesktop(port,password)
            }
        }
    }
    func loadDesktop(_ port:Int,_ secret:String) {
        desktopPort=port
        password=secret
        web.load(URLRequest(url:URL(string:"http://127.0.0.1:\(port)/")!))
    }
}

final class ConnectionSettings:NSWindowController, NSWindowDelegate, NSTextFieldDelegate {
    weak var client:Client?
    let host=NSTextField()
    let port=NSTextField()
    let username=NSTextField()
    let password=NSSecureTextField()
    let status=NSTextField(labelWithString:"")
    let test=NSButton(title:"测试连接",target:nil,action:nil)
    let save=NSButton(title:"保存并连接",target:nil,action:nil)
    var generation=UUID()
    init(_ owner:Client) {
        client=owner
        let win=NSWindow(contentRect:NSMakeRect(0,0,496,330),styleMask:[.titled,.closable],backing:.buffered,defer:false)
        super.init(window:win)
        win.title="连接设置"
        win.delegate=self
        win.center()
        let view=win.contentView!
        func add(_ v:NSView,_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) {
            v.frame=NSMakeRect(x,y,w,h)
            view.addSubview(v)
        }
        func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat) -> NSTextField {
            let v=NSTextField(labelWithString:text)
            add(v,x,y,width,20)
            return v
        }
        label("远程 Docker 微信",24,285,440).font = .systemFont(ofSize:16,weight:.semibold)
        label("填写远程微信服务地址及登录凭据，密码保存在 Mac 钥匙串。",24,260,448).textColor = .secondaryLabelColor
        _=label("服务器地址",24,224,320)
        _=label("端口",371,224,100)
        host.placeholderString="例如 nas.example.com"
        port.placeholderString="服务端口"
        host.delegate=self
        port.delegate=self
        add(host,24,194,333,26)
        add(port,371,194,101,26)
        _=label("用户名",24,154,150)
        _=label("密码",188,154,280)
        add(username,24,124,150,26)
        add(password,188,124,284,26)
        username.delegate=self
        password.delegate=self
        password.placeholderString="留空使用此地址和账号已保存的密码"
        status.maximumNumberOfLines=2
        status.cell?.wraps=true
        add(status,24,65,448,44)
        test.target=self;test.action=#selector(check)
        add(test,18,17,110,34)
        let cancel=NSButton(title:"取消",target:self,action:#selector(dismissSettings))
        cancel.keyEquivalent="\u{1b}"
        add(cancel,268,17,84,34)
        save.target=self;save.action=#selector(commit)
        save.keyEquivalent="\r"
        add(save,353,17,125,34)
        win.initialFirstResponder=host
        restore()
    }
    required init?(coder:NSCoder) {fatalError()}
    func restore() {
        let parts=Backend.address.split(separator:":",omittingEmptySubsequences:false)
        host.stringValue=parts.dropLast().joined(separator:":")
        port.stringValue=String(parts.last ?? "")
        username.stringValue=Backend.username
        password.stringValue=""
        refresh()
        status.stringValue = !Backend.address.isEmpty ? "当前配置  "+Backend.address : "请填写远程服务的用户名和密码。"
        setTesting(false)
    }
    func refresh() {
        status.stringValue=""
        status.textColor = .secondaryLabelColor
    }
    func controlTextDidChange(_ obj:Notification) {refresh()}
    func windowWillClose(_ note:Notification) {generation=UUID();restore()}
    @objc func dismissSettings(){window?.close()}
    func setTesting(_ running:Bool) {
        for v:NSControl in [test,save,host,port,username,password] {v.isEnabled = !running}
    }
    func error(_ text:String){status.stringValue=text;status.textColor = .systemRed}
    @objc func check(){verify(false)}
    @objc func commit(){verify(true)}
    func verify(_ apply:Bool,trust:String="") {
        guard let client,!client.busy else {error("当前连接正在启动，请稍后再试。");return}
        let h=host.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        let p=port.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !h.isEmpty, h.range(of:"^[A-Za-z0-9.-]+$|^\\[?[0-9A-Fa-f:]+\\]?$",options:.regularExpression) != nil else {
            error("请填写 IP 或域名，端口单独填写。");return
        }
        guard let n=UInt16(p),n>0 else {error("端口范围为 1 到 65535。");return}
        let address=h+":"+String(n)
        let user=username.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !user.isEmpty,!user.contains(":") else {error("请填写有效的用户名。");return}
        let request=try! JSONSerialization.data(withJSONObject:[password.stringValue,trust,apply] as [Any])
        setTesting(true)
        status.textColor = .secondaryLabelColor
        status.stringValue="正在验证账号和微信服务…"
        let id=UUID()
        generation=id
        DispatchQueue.global().async {
            let p=Process(),input=Pipe(),out=Pipe()
            p.executableURL=URL(fileURLWithPath:Backend.executable)
            p.arguments=[address,user,"check"]
            p.standardInput=input
            p.standardOutput=out
            p.standardError=FileHandle.nullDevice
            var reply=""
            do {
                try p.run()
                try input.fileHandleForWriting.write(contentsOf:request)
                try input.fileHandleForWriting.close()
                reply=String(decoding:out.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
                p.waitUntilExit()
            } catch {}
            let result=reply
            DispatchQueue.main.async {
                guard self.generation==id else {return}
                self.setTesting(false)
                if result.hasPrefix("trust "),trust.isEmpty {
                    let digest=String(result.dropFirst(6))
                    let alert=NSAlert()
                    alert.messageText="首次连接到 "+address
                    alert.informativeText="请核对服务器的 SHA-256 指纹，确认后才会发送密码。\n"+digest
                    alert.addButton(withTitle:"取消")
                    alert.addButton(withTitle:"信任并继续")
                    if alert.runModal() == .alertSecondButtonReturn {self.verify(apply,trust:digest)}
                    return
                }
                guard result=="ok" else {self.error("连接失败，请检查服务地址、用户名、密码和网络。");return}
                self.status.stringValue="连接成功，账号验证通过。"
                self.status.textColor = .systemGreen
                guard apply else {return}
                guard !client.busy else {self.error("请等当前连接完成后再保存。");return}
                Backend.prefs.set(address,forKey:"nasAddress")
                Backend.prefs.set(user,forKey:"remoteUser")
                Backend.prefs.removeObject(forKey:"certificateFolder")
                self.window?.close()
                client.connect()
            }
        }
    }
}
