import AppKit
import ScreenCaptureKit
import AVFoundation

struct CaptureError:LocalizedError{let text:String;var errorDescription:String?{text}}
func captureConfig(_ display:SCDisplay,_ region:CGRect?,_ scale:CGFloat)->SCStreamConfiguration {
    let c=SCStreamConfiguration();let rect=region ?? CGRect(x:0,y:0,width:display.width,height:display.height)
    c.sourceRect=rect;c.width=max(2,Int(rect.width*scale)/2*2);c.height=max(2,Int(rect.height*scale)/2*2)
    c.pixelFormat=kCVPixelFormatType_32BGRA;c.showsCursor=false;c.capturesAudio=false;c.queueDepth=5;c.minimumFrameInterval=CMTime(value:1,timescale:15)
    return c
}
final class Recorder:NSObject,SCStreamOutput,SCStreamDelegate {
    let queue=DispatchQueue(label:"br.com.fhcalmeida.anotador.recording")
    var stream:SCStream?;var writer:AVAssetWriter?;var input:AVAssetWriterInput?;var started=false;var frameCount=0;var output:URL?
    var onFailure:((Error)->Void)?
    func start(filter:SCContentFilter,config:SCStreamConfiguration,url:URL)async throws {
        let writer=try AVAssetWriter(outputURL:url,fileType:.mp4)
        let input=AVAssetWriterInput(mediaType:.video,outputSettings:[AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:config.width,AVVideoHeightKey:config.height])
        input.expectsMediaDataInRealTime=true
        guard writer.canAdd(input)else{throw CaptureError(text:"Não foi possível configurar o vídeo.")};writer.add(input)
        guard writer.startWriting()else{throw writer.error ?? CaptureError(text:"Falha ao abrir vídeo.")}
        self.writer=writer;self.input=input;output=url;started=false;frameCount=0
        let stream=SCStream(filter:filter,configuration:config,delegate:self);self.stream=stream
        try stream.addStreamOutput(self,type:.screen,sampleHandlerQueue:queue)
        do{try await stream.startCapture()}catch{writer.cancelWriting();self.stream=nil;throw error}
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer sampleBuffer:CMSampleBuffer,of type:SCStreamOutputType){
        guard type == .screen,sampleBuffer.isValid,let writer,let input,writer.status == .writing else{return}
        if let attachments=CMSampleBufferGetSampleAttachmentsArray(sampleBuffer,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]],let raw=attachments.first?[.status] as? Int,SCFrameStatus(rawValue:raw) != .complete{return}
        guard CMSampleBufferGetImageBuffer(sampleBuffer) != nil else{return}
        if !started{writer.startSession(atSourceTime:sampleBuffer.presentationTimeStamp);started=true}
        if input.isReadyForMoreMediaData{if input.append(sampleBuffer){frameCount+=1}else if let error=writer.error{DispatchQueue.main.async{self.onFailure?(error)}}}
    }
    func stream(_ stream:SCStream,didStopWithError error:Error){DispatchQueue.main.async{self.onFailure?(error)}}
    func stop()async throws -> URL {
        guard let stream,let writer,let input,let url=output else{throw CaptureError(text:"Nenhuma gravação em andamento.")}
        self.stream=nil;try? await stream.stopCapture()
        await withCheckedContinuation{continuation in queue.async{input.markAsFinished();continuation.resume()}}
        guard started && frameCount>0 else{writer.cancelWriting();try? FileManager.default.removeItem(at:url);throw CaptureError(text:"Nenhum quadro foi recebido. Confira a permissão de gravação de tela.")}
        await writer.finishWriting();self.writer=nil;self.input=nil
        guard writer.status == .completed else{throw writer.error ?? CaptureError(text:"O vídeo não foi concluído.")};return url
    }
}
