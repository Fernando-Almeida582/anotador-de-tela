import AppKit

enum Tool:String,CaseIterable {case pen="Caneta",arrow="Seta",rectangle="Retângulo",text="Texto",eraser="Borracha",region="Área"}
struct Mark {
    var tool:Tool;var points:[NSPoint];var color:NSColor;var width:CGFloat;var text=""
    var rect:NSRect{guard let a=points.first,let b=points.last else{return .zero};return NSRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y))}
    func draw(){
        guard let a=points.first,let b=points.last else{return}
        color.setStroke();let p=NSBezierPath();p.lineWidth=width;p.lineCapStyle = .round;p.lineJoinStyle = .round
        switch tool {
        case .pen:p.move(to:a);for point in points.dropFirst(){p.line(to:point)};p.stroke()
        case .rectangle:let shape=NSBezierPath(rect:rect);shape.lineWidth=width;shape.stroke()
        case .arrow:
            p.move(to:a);p.line(to:b);let angle=atan2(b.y-a.y,b.x-a.x),length=max(14,width*4)
            p.move(to:NSPoint(x:b.x-length*cos(angle-0.5),y:b.y-length*sin(angle-0.5)));p.line(to:b);p.line(to:NSPoint(x:b.x-length*cos(angle+0.5),y:b.y-length*sin(angle+0.5)));p.stroke()
        case .text:
            (text as NSString).draw(at:a,withAttributes:[.font:NSFont.systemFont(ofSize:max(18,width*6),weight:.semibold),.foregroundColor:color])
        default:break
        }
    }
    func hit(_ point:NSPoint)->Bool {
        if tool == .text {return NSRect(origin:points[0],size:(text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:max(18,width*6),weight:.semibold)])).insetBy(dx:-8,dy:-8).contains(point)}
        if tool == .rectangle{return rect.insetBy(dx:-10,dy:-10).contains(point) && !rect.insetBy(dx:10,dy:10).contains(point)}
        for (a,b) in zip(points,points.dropFirst()){
            let dx=b.x-a.x,dy=b.y-a.y,d=dx*dx+dy*dy
            let t=d==0 ? 0:max(0,min(1,((point.x-a.x)*dx+(point.y-a.y)*dy)/d))
            if hypot(point.x-a.x-t*dx,point.y-a.y-t*dy)<max(10,width){return true}
        };return false
    }
}
final class OverlayPanel:NSPanel {override var canBecomeKey:Bool{true};override var canBecomeMain:Bool{false}}
final class Canvas:NSView {
    weak var controller:Controller?
    var marks=[Mark]();var undoStates=[[Mark]]();var draft:Mark?;var region:NSRect?;var showMarks=true
    override var isFlipped:Bool{true};override var acceptsFirstResponder:Bool{true}
    override func draw(_ dirtyRect:NSRect){
        if showMarks{for mark in marks{mark.draw()};draft?.draw()}
        if controller?.tool == .region,let rect=draft?.rect ?? region{NSColor.systemBlue.setStroke();let p=NSBezierPath(rect:rect);p.lineWidth=2;p.setLineDash([6,4],count:2,phase:0);p.stroke()}
    }
    override func mouseDown(with event:NSEvent){
        guard let c=controller else{return};c.active=self
        let point=convert(event.locationInWindow,from:nil)
        if c.tool == .eraser{remember();erase(point);return}
        if c.tool == .text {
            let alert=NSAlert();alert.messageText="Texto da anotação";alert.addButton(withTitle:"Inserir");alert.addButton(withTitle:"Cancelar")
            let field=NSTextField(frame:NSRect(x:0,y:0,width:300,height:28));alert.accessoryView=field
            if alert.runModal() == .alertFirstButtonReturn && !field.stringValue.isEmpty {remember();marks.append(Mark(tool:.text,points:[point],color:c.color,width:c.width,text:field.stringValue));needsDisplay=true};return
        }
        draft=Mark(tool:c.tool,points:[point,point],color:c.color,width:c.width);needsDisplay=true
    }
    override func mouseDragged(with event:NSEvent){
        let point=convert(event.locationInWindow,from:nil)
        if controller?.tool == .eraser{erase(point);return}
        if draft?.tool == .pen{draft?.points.append(point)}else{draft?.points[1]=point};needsDisplay=true
    }
    override func mouseUp(with event:NSEvent){
        guard let draft else{return}
        if draft.tool == .region{region=draft.rect.intersection(bounds);if region!.width<2 || region!.height<2{region=nil}}
        else{remember();marks.append(draft)}
        self.draft=nil;needsDisplay=true
    }
    override func keyDown(with event:NSEvent){if event.keyCode==53{draft=nil;needsDisplay=true;controller?.pause()}else{super.keyDown(with:event)}}
    func remember(){undoStates.append(marks);if undoStates.count>100{undoStates.removeFirst()}}
    func erase(_ point:NSPoint){if let index=marks.lastIndex(where:{$0.hit(point)}){marks.remove(at:index);needsDisplay=true}}
    func undo(){if let last=undoStates.popLast(){marks=last;needsDisplay=true}}
    func clear(){remember();marks=[];needsDisplay=true}
}
