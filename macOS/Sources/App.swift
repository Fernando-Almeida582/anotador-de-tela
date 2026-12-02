import AppKit
import SwiftUI
import ScreenCaptureKit
import Carbon

@main struct AnotadorApp {
    static func main(){
        if CommandLine.arguments.contains("--self-test"){
            let mark=Mark(tool:.rectangle,points:[NSPoint(x:50,y:60),NSPoint(x:10,y:20)],color:.red,width:3)
            guard mark.rect==NSRect(x:10,y:20,width:40,height:40),mark.hit(NSPoint(x:10,y:40)),!mark.hit(NSPoint(x:30,y:40))else{exit(1)}
            print("Anotador: geometria e borracha OK");return
        }
        let app=NSApplication.shared;let controller=Controller();app.delegate=controller;app.setActivationPolicy(.accessory);app.run();withExtendedLifetime(controller){}
    }
}
@MainActor final class Controller:NSObject,NSApplicationDelegate,ObservableObject {
    @Published var tool:Tool = .pen
    @Published var color:NSColor = .systemRed
    @Published var width:CGFloat=3
    @Published var drawing=true
    @Published var recording=false
    @Published var busy=false
    var panels=[OverlayPanel]();var toolbar:NSPanel!;var status:NSStatusItem!;var active:Canvas?
    var recorder:Recorder?;var hotkeys=[EventHotKeyRef]();var handler:EventHandlerRef?
    var lensFiles=[URL]();var quitting=false
    func applicationDidFinishLaunching(_ notification:Notification){
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength);status.button?.image=NSImage(systemSymbolName:"pencil.tip.crop.circle",accessibilityDescription:"Anotador de Tela")
        let menu=NSMenu();for (title,selector,key) in [("Ativar / pausar desenho",#selector(toggle),""),("Mostrar barra",#selector(showToolbar),""),("Ocultar / mostrar marcas",#selector(toggleMarks),""),("Salvar PNG",#selector(savePNG),""),("Iniciar / parar gravação",#selector(toggleRecording),""),("Sair",#selector(quit),"q")] {
            let item=menu.addItem(withTitle:title,action:selector,keyEquivalent:key);item.target=self
        };status.menu=menu
        toolbar=NSPanel(contentRect:NSRect(x:0,y:0,width:940,height:116),styleMask:[.titled,.utilityWindow,.nonactivatingPanel],backing:.buffered,defer:false)
        toolbar.title="Anotador de Tela";toolbar.level = .floating;toolbar.isFloatingPanel=true;toolbar.isReleasedWhenClosed=false;toolbar.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];toolbar.contentView=NSHostingView(rootView:ToolsView().environmentObject(self));toolbar.center()
        rebuild();showToolbar();registerShortcuts()
        NotificationCenter.default.addObserver(self,selector:#selector(rebuild),name:NSApplication.didChangeScreenParametersNotification,object:nil)
    }
    @objc func rebuild(){
        guard !recording else{return};panels.forEach{$0.orderOut(nil)};panels=[]
        for screen in NSScreen.screens {
            let p=OverlayPanel(contentRect:screen.frame,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            p.isOpaque=false;p.backgroundColor = .clear;p.hasShadow=false;p.level = .floating;p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];p.ignoresMouseEvents = !drawing
            let view=Canvas(frame:NSRect(origin:.zero,size:screen.frame.size));view.controller=self;p.contentView=view;p.orderFrontRegardless();panels.append(p)
        };active=panels.first?.contentView as? Canvas;toolbar?.orderFrontRegardless()
    }
    @objc func showToolbar(){toolbar.orderFrontRegardless()}
    @objc func toggle(){drawing.toggle();for panel in panels{panel.ignoresMouseEvents = !drawing};showToolbar()}
    func pause(){if drawing{toggle()}else{toolbar.orderOut(nil)}}
    @objc func toggleMarks(){for p in panels{if let view=p.contentView as? Canvas{view.showMarks.toggle();view.needsDisplay=true}}}
    func screenForActive()->NSScreen? {panels.first(where:{$0.contentView===active})?.screen}
    func permission()throws {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()else{throw CaptureError(text:"Ative Anotador de Tela em Ajustes do Sistema → Privacidade e Segurança → Gravação de Tela. Depois reabra o aplicativo.")}
    }
    func configuration()async throws -> (SCContentFilter,SCStreamConfiguration) {
        try permission();guard let screen=screenForActive(),let id=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else{throw CaptureError(text:"Selecione um monitor desenhando nele.")}
        let content=try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
        guard let display=content.displays.first(where:{$0.displayID==id})else{throw CaptureError(text:"Monitor indisponível.")}
        let excluded=content.windows.filter{$0.windowID==CGWindowID(toolbar.windowNumber)}
        return (SCContentFilter(display:display,excludingWindows:excluded),captureConfig(display,active?.region ?? CGRect(origin:.zero,size:screen.frame.size),screen.backingScaleFactor))
    }
    func image(withMarks:Bool=true)async throws -> CGImage {
        let oldTool=tool;if tool == .region{tool = .pen;panels.forEach{$0.contentView?.needsDisplay=true;$0.contentView?.displayIfNeeded()}}
        defer{tool=oldTool}
        let previous=panels.compactMap{$0.contentView as? Canvas}.map{$0.showMarks}
        if !withMarks{for p in panels{(p.contentView as? Canvas)?.showMarks=false;p.contentView?.displayIfNeeded()}}
        defer{if !withMarks{for (p,visible) in zip(panels,previous){(p.contentView as? Canvas)?.showMarks=visible;p.contentView?.needsDisplay=true}}}
        let (filter,config)=try await configuration()
        return try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
    }
    func report(_ error:Error){let alert=NSAlert();alert.messageText="Anotador de Tela";alert.informativeText=error.localizedDescription;alert.runModal()}
    func png(_ image:CGImage)throws -> Data {guard let data=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])else{throw CaptureError(text:"Erro ao gerar PNG.")};return data}
    @objc func savePNG(){save(choose:false)}
    func save(choose:Bool){guard !busy else{return};busy=true;Task{@MainActor in defer{busy=false};do{
        let data=try await png(image());let url:URL
        if choose{let panel=NSSavePanel();panel.allowedContentTypes=[.png];panel.nameFieldStringValue="Anotacao.png";guard panel.runModal() == .OK,let selected=panel.url else{return};url=selected}
        else{let dir=FileManager.default.urls(for:.picturesDirectory,in:.userDomainMask)[0].appendingPathComponent("Anotador");try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);url=dir.appendingPathComponent("Anotacao-\(Int(Date().timeIntervalSince1970)).png")}
        try data.write(to:url,options:.atomic);NSWorkspace.shared.activateFileViewerSelecting([url])
    }catch{report(error)}}}
    func copy(){guard !busy else{return};busy=true;Task{@MainActor in defer{busy=false};do{let data=try await png(image());NSPasteboard.general.clearContents();NSPasteboard.general.setData(data,forType:.png)}catch{report(error)}}}
    func lens(){guard !busy else{return};busy=true;Task{@MainActor in defer{busy=false};do{
        let data=try await png(image(withMarks:false))
        let alert=NSAlert();alert.messageText="Pesquisar este recorte no Google Lens?";alert.informativeText="O navegador enviará a imagem da área selecionada, sem as anotações, ao Google. Use Área para limitar o conteúdo antes de continuar.";alert.addButton(withTitle:"Continuar");alert.addButton(withTitle:"Cancelar");guard alert.runModal() == .alertFirstButtonReturn else{return}
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent("Anotador-\(UUID().uuidString)");try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700]);lensFiles.append(dir)
        let url=dir.appendingPathComponent("Lens.html")
        let html="""
        <!doctype html><meta charset="utf-8"><title>Anotador • Google Lens</title><p>Envie o recorte selecionado ao Google Lens.</p><form id="form" method="post" enctype="multipart/form-data" action="https://lens.google.com/v3/upload?ep=cntpubb&hl=pt-BR"><input type="file" id="file" name="encoded_image"><button>Pesquisar no Google Lens</button></form><script>const data=Uint8Array.from(atob('\(data.base64EncodedString())'),c=>c.charCodeAt(0));const transfer=new DataTransfer();transfer.items.add(new File([data],'recorte.png',{type:'image/png'}));document.getElementById('file').files=transfer.files;</script>
        """
        try html.write(to:url,atomically:true,encoding:.utf8);NSWorkspace.shared.open(url)
    }catch{report(error)}}}
    @objc func toggleRecording(){guard !busy else{return};busy=true;Task{@MainActor in defer{busy=false};do{
        if let recorder {let url=try await recorder.stop();self.recorder=nil;recording=false;NSWorkspace.shared.activateFileViewerSelecting([url])}
        else{if tool == .region{tool = .pen;panels.forEach{$0.contentView?.needsDisplay=true}};let (filter,config)=try await configuration();let dir=FileManager.default.urls(for:.moviesDirectory,in:.userDomainMask)[0].appendingPathComponent("Anotador");try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let recorder=Recorder();recorder.onFailure={[weak self] error in self?.recordingFailed(error)}
            try await recorder.start(filter:filter,config:config,url:dir.appendingPathComponent("Gravacao-\(Int(Date().timeIntervalSince1970)).mp4"));self.recorder=recorder;recording=true
        }
    }catch{recorder=nil;recording=false;report(error)}}}
    func recordingFailed(_ error:Error){guard recorder != nil else{return};let failed=recorder;recorder=nil;recording=false;Task{@MainActor in if let failed{_ = try? await failed.stop()};report(error)}}
    @objc func quit(){NSApp.terminate(nil)}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        guard let recorder else{return .terminateNow};guard !quitting else{return .terminateLater};quitting=true
        Task{@MainActor in do{_ = try await recorder.stop()}catch{report(error)};self.recorder=nil;NSApp.reply(toApplicationShouldTerminate:true)};return .terminateLater
    }
    func applicationWillTerminate(_ notification:Notification){for key in hotkeys{UnregisterEventHotKey(key)};if let handler{RemoveEventHandler(handler)};for file in lensFiles{try? FileManager.default.removeItem(at:file)}}
    func registerShortcuts(){
        var type=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        let context=Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(),{_,event,context in
            guard let event,let context else{return OSStatus(eventNotHandledErr)};var id=EventHotKeyID()
            GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)
            let c=Unmanaged<Controller>.fromOpaque(context).takeUnretainedValue()
            switch id.id{case 1:c.toggle();case 2:c.toggleMarks();case 3:c.savePNG();case 4:c.toggleRecording();default:break};return noErr
        },1,&type,context,&handler)
        for (id,key) in [(1,kVK_ANSI_A),(2,kVK_ANSI_H),(3,kVK_ANSI_S),(4,kVK_ANSI_R)]{var ref:EventHotKeyRef?;let code=RegisterEventHotKey(UInt32(key),UInt32(cmdKey|optionKey),EventHotKeyID(signature:0x414E4F54,id:UInt32(id)),GetApplicationEventTarget(),0,&ref);if code==noErr,let ref{hotkeys.append(ref)}else{NSLog("Atalho indisponível: %d",key)}}
    }
}
struct ToolsView:View {
    @EnvironmentObject var c:Controller
    var body:some View{VStack(spacing:10){HStack{
        Picker("Ferramenta",selection:$c.tool){ForEach(Tool.allCases,id:\.self){Text($0.rawValue)}}.frame(width:210)
        ColorPicker("Cor",selection:Binding(get:{Color(nsColor:c.color)},set:{c.color=NSColor($0)})).frame(width:95)
        Slider(value:$c.width,in:1...12).frame(width:85)
        Button("Desfazer"){c.active?.undo()};Button("Limpar"){c.active?.clear()};Button("Tela inteira"){c.active?.region=nil;c.active?.needsDisplay=true}.disabled(c.recording)
        Button(c.drawing ? "Pausar":"Retomar"){c.toggle()}
    };HStack{
        Button("Salvar PNG"){c.savePNG()};Button("Salvar…"){c.save(choose:true)};Button("Copiar"){c.copy()};Button("Lens"){c.lens()}
        Button(c.recording ? "⏹ Parar gravação":"⏺ Gravar"){c.toggleRecording()}.tint(c.recording ? .red:.accentColor)
        Text("⌘⌥A desenho • ⌘⌥S salvar • ⌘⌥R vídeo").font(.caption).foregroundStyle(.secondary)
    }}.padding(12).disabled(c.busy)
    }
}
