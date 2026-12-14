import Cocoa
import WebKit

class Surface: WKWebView {
    var dropped: ([URL])->Void = {_ in}
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        evaluateJavaScript("document.body.classList.add('over')")
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { clear() }
    func clear(){evaluateJavaScript("document.body.classList.remove('over')")}
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        clear()
        guard let urls = sender.draggingPasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] else{return false}
        dropped(urls)
        return true
    }
}
enum Failure: Error {case message(String)}
class Studio: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    var window:NSWindow!
    var web:Surface!
    var files=[URL](), folder:URL?, result:URL?
    var busy=false, cancelled=false
    var process:Process?
    func applicationDidFinishLaunching(_ notification:Notification){
        let menu=NSMenu()
        let sub=NSMenu()
        sub.addItem(withTitle:"Quit Field Trip",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let item=NSMenuItem();menu.addItem(item);item.submenu=sub
        NSApp.mainMenu=menu
        let config=WKWebViewConfiguration()
        config.userContentController.add(self,name:"app")
        web=Surface(frame:.zero,configuration:config)
        web.navigationDelegate=self
        web.registerForDraggedTypes([.fileURL])
        web.dropped=add
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:880,height:685),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.title="Field Trip"
        window.contentMinSize=NSSize(width:730,height:580)
        window.contentView=web
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        let page=Bundle.main.url(forResource:"index",withExtension:"html")!
        web.loadFileURL(page,allowingReadAccessTo:page)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if busy { stop(); quitting=true; return .terminateLater }
        return .terminateNow
    }
    var quitting=false
    func emit(_ data:[String:Any]){
        let json=try! JSONSerialization.data(withJSONObject:data)
        web.evaluateJavaScript("update("+String(decoding:json,as:UTF8.self)+")")
    }
    func refresh(){
        result=nil
        emit(["files":files.map{$0.lastPathComponent},"folder":folder?.path ?? "Next to originals"])
    }
    func add(_ urls:[URL]){
        guard !busy else{return}
        for u in urls where ["dv","dif","avi","mov","mp4","mxf","mkv","mpg","mpeg","mts","m2ts","vob","mod"].contains(u.pathExtension.lowercased()) && !files.contains(u){files.append(u)}
        refresh()
        if files.isEmpty{emit(["error":"Choose a PAL video such as DV, AVI or MOV."])}
    }
    func stop(){cancelled=true; if let p=process,p.isRunning{p.terminate()}}
    func userContentController(_ controller:WKUserContentController,didReceive message:WKScriptMessage){
        guard let a=message.body as? [String:String],let op=a["op"] else{return}
        if busy {if op=="stop"{stop()};return}
        switch op {
        case "pick","folder":
            let panel=NSOpenPanel()
            panel.canChooseDirectories=op=="folder"
            panel.canChooseFiles=op=="pick"
            panel.allowsMultipleSelection=op=="pick"
            if panel.runModal() == .OK {
                if op=="pick"{add(panel.urls)}else{folder=panel.url;refresh()}
            }
        case "reset":folder=nil;refresh()
        case "remove":if let i=Int(a["i"] ?? ""),files.indices.contains(i){files.remove(at:i);refresh()}
        case "show":if let u=result{NSWorkspace.shared.activateFileViewerSelecting([u])}
        case "start":
            guard !files.isEmpty else{return}
            busy=true;cancelled=false;result=nil
            let sample=a["length"]=="sample"
            let parity=["tff","auto"].contains(a["order"]) ? a["order"]! : "bff"
            emit(["progress":0,"status":"Checking tape…"])
            DispatchQueue.global(qos:.userInitiated).async{self.convert(sample,parity)}
        default:break
        }
    }
    func run(_ tool:String,_ args:[String],_ progress:((Double)->Void)?=nil)throws->String{
        let p=Process(),pipe=Pipe()
        guard let path=["/opt/homebrew/bin/","/usr/local/bin/"].map({$0+tool}).first(where:{FileManager.default.isExecutableFile(atPath:$0)}) else{throw Failure.message("Install FFmpeg with brew install ffmpeg.")}
        p.executableURL=URL(fileURLWithPath:path);p.arguments=args
        p.standardOutput=pipe;p.standardError=pipe
        try DispatchQueue.main.sync{
            if cancelled{throw Failure.message("Stopped")}
            try p.run();process=p
        }
        var log="",pending=""
        while true{
            let d=pipe.fileHandleForReading.availableData
            if d.isEmpty{break}
            let s=String(decoding:d,as:UTF8.self)
            log=String((log+s).suffix(8192))
            pending+=s
            while let end=pending.firstIndex(of:"\n"){
                let line=pending[..<end]
                if line.hasPrefix("out_time_us="),let v=Double(line.dropFirst(12)){progress?(v/1e6)}
                pending.removeSubrange(...end)
            }
        }
        p.waitUntilExit()
        DispatchQueue.main.sync{process=nil}
        guard p.terminationStatus==0 else{throw Failure.message(log.split(separator:"\n").first(where:{!$0.contains("=")}).map(String.init) ?? "Conversion failed. Check free space and input.")}
        return log
    }
    func confirmProRes(_ file:URL, sample:Bool)->Bool {
        let alert=NSAlert()
        alert.messageText=file.lastPathComponent+" is already 50p"
        alert.informativeText="This video already has 50 full frames per second. You can use it as it is. "+(sample ? "Export the first minute as ProRes 422 without deinterlacing?" : "Export the full video as ProRes 422 without deinterlacing? Long recordings can use hundreds of GB.")
        alert.addButton(withTitle:"Cancel")
        alert.addButton(withTitle:"Export ProRes")
        return alert.runModal() == .alertSecondButtonReturn
    }
    func convert(_ sample:Bool,_ parity:String){
        var completed=0,last:URL?,errorText=""
        do{
            for (i,u) in files.enumerated(){
                let info=try run("ffprobe",["-v","error","-select_streams","v:0","-show_entries","stream=r_frame_rate,avg_frame_rate,field_order:format=duration","-of","json",u.path])
                guard let j=try JSONSerialization.jsonObject(with:Data(info.utf8)) as? [String:Any],
                      let s=(j["streams"] as? [[String:Any]])?.first,
                      let rate=s["r_frame_rate"] as? String else{throw Failure.message("Could not read the video frame rate.")}
                let order=s["field_order"] as? String ?? "unknown"
                let avg=s["avg_frame_rate"] as? String ?? ""
                let already50p=order=="progressive" && (avg=="50/1" || (rate=="50/1" && (avg=="0/0" || avg.isEmpty)))
                guard already50p || rate=="25/1" || avg=="25/1" else{
                    let parts=(avg.isEmpty || avg=="0/0" ? rate:avg).split(separator:"/").compactMap{Double($0)}
                    let fps=parts.count==2 && parts[1]>0 ? String(format:"%.3g",parts[0]/parts[1]):rate
                    throw Failure.message("Detected "+fps+" fps. For 50i conversion, choose the original recording with 25 interlaced frames per second.")
                }
                if already50p {
                    let proceed=DispatchQueue.main.sync { !cancelled && confirmProRes(u,sample:sample) }
                    if !proceed{throw Failure.message("Already 50p. No conversion needed. Export stopped.")}
                } else if order=="progressive" {
                    let proceed=DispatchQueue.main.sync { () -> Bool in
                        guard !cancelled else{return false}
                        let alert=NSAlert()
                        alert.messageText=u.lastPathComponent+" is marked 25p"
                        alert.informativeText="Only deinterlace if movement shows comb-like horizontal lines. True progressive footage has no extra fields to recover and may lose detail."
                        alert.addButton(withTitle:"Cancel")
                        alert.addButton(withTitle:"Deinterlace anyway")
                        return alert.runModal() == .alertSecondButtonReturn
                    }
                    if !proceed{throw Failure.message("Skipped progressive footage. Batch stopped.")}
                }
                let seconds=Double((j["format"] as? [String:String])?["duration"] ?? "") ?? 0
                let total=sample ? min(seconds,60):seconds
                let dir=folder ?? u.deletingLastPathComponent()
                let base=u.deletingPathExtension().lastPathComponent+"-50p"+(sample ? "-test":"")
                let tmp=dir.appendingPathComponent("."+UUID().uuidString+".mov")
                defer{try? FileManager.default.removeItem(at:tmp)}
                var args=["-nostdin","-v","error","-progress","pipe:1","-i",u.path,"-map","0:v:0","-map","0:a?"]
                if sample{args+=["-t","60"]}
                if !already50p {args+=["-vf","bwdif=mode=send_field:parity="+parity+":deint=all"]}
                args+=["-r","50","-c:v","prores_ks","-profile:v","2","-pix_fmt","yuv422p10le","-field_order","progressive","-c:a","pcm_s16le","-n",tmp.path]
                _=try run("ffmpeg",args){t in
                    let fraction=total>0 ? min(0.999,t/total):0
                    DispatchQueue.main.async{
                        self.emit(["progress":(Double(i)+fraction)/Double(self.files.count),"status":"Tape \(i+1) of \(self.files.count) · \(Int(t))s converted"])
                    }
                }
                if DispatchQueue.main.sync(execute:{cancelled}){break}
                var out=dir.appendingPathComponent(base+".mov"),n=2
                while FileManager.default.fileExists(atPath:out.path){out=dir.appendingPathComponent(base+"-\(n).mov");n+=1}
                try FileManager.default.moveItem(at:tmp,to:out)
                last=out;completed+=1
            }
        }catch Failure.message(let m){errorText=m}
        catch{errorText=error.localizedDescription}
        DispatchQueue.main.async{[completed,last,errorText] in
            self.busy=false;self.result=last
            let status=self.cancelled ? "Stopped · \(completed) saved" : errorText.isEmpty ? "Done · \(completed) saved" : self.files[completed].lastPathComponent+" — "+errorText
            self.emit(["done":status,"saved":last != nil])
            if self.quitting{NSApp.reply(toApplicationShouldTerminate:true)}
        }
    }
}
let app=NSApplication.shared
let studio=Studio()
app.setActivationPolicy(.regular)
app.delegate=studio
app.run()
