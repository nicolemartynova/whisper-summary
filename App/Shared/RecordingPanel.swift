import AVFoundation
import SwiftUI

struct MicrophoneReading {
    var seconds = 0
    var level = 0.0
    var paused = false

    init(_ recorder: AVAudioRecorder? = nil) {
        guard let recorder else { return }
        recorder.updateMeters()
        seconds = Int(recorder.currentTime)
        paused = !recorder.isRecording
        // Map speech levels to the available height. Silence stays on the baseline.
        level = paused ? 0 : min(1, max(0, (Double(recorder.averagePower(forChannel:0)) + 60) / 54))
    }
}

struct RecordingPanel: View {
    let reading: () -> MicrophoneReading
    let finish: () -> Void
    @State private var sample = MicrophoneReading()
    @State private var levels = [Double](repeating:0,count:60)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing:14) {
            #if !os(watchOS)
            Text("Новая запись").font(.title2.bold())
            #endif
            Label(sample.paused ? "Микрофон приостановлен" : "Идёт запись",systemImage:"circle.fill")
                .font(.caption).foregroundStyle(.red)
            Text(String(format:"%02d:%02d",sample.seconds / 60,sample.seconds % 60))
                .font(.system(size:timerSize,weight:.medium,design:.rounded)).monospacedDigit()
                .accessibilityLabel("Длительность записи").accessibilityValue("\(sample.seconds) секунд")
            Canvas { context,size in
                let step = size.width / CGFloat(levels.count)
                for (index,level) in levels.enumerated() {
                    let height = max(2,size.height * level)
                    let width = max(1,step*0.54)
                    let rect = CGRect(x:CGFloat(index)*step,y:(size.height-height)/2,width:width,height:height)
                    context.fill(Path(roundedRect:rect,cornerRadius:width/2),with:.foreground)
                }
            }.frame(height:waveHeight).accessibilityHidden(true)
            Button(action:finish) { Label("Завершить",systemImage:"stop.fill") }
                .buttonStyle(.borderedProminent).tint(.red)
        }
        .padding(panelPadding)
        #if os(macOS)
        .frame(minWidth:390,minHeight:260)
        #endif
        .interactiveDismissDisabled()
        .task {
            while !Task.isCancelled {
                sample = reading()
                levels.removeFirst()
                levels.append(sample.level)
                do { try await Task.sleep(for:.milliseconds(reduceMotion ? 250 : 85)) } catch { break }
            }
        }
    }
    #if os(watchOS)
    private let timerSize: CGFloat = 32
    private let waveHeight: CGFloat = 22
    private let panelPadding: CGFloat = 4
    #else
    private let timerSize: CGFloat = 52
    private let waveHeight: CGFloat = 62
    private let panelPadding: CGFloat = 24
    #endif
}

#if !os(watchOS)
/// A short envelope from the beginning of the imported audio, including movie soundtracks.
private func fileEnvelope(_ url:URL) async -> [Double] {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let asset = AVURLAsset(url:url)
    do {
        guard let track = try await asset.loadTracks(withMediaType:.audio).first else { return [] }
        let reader = try AVAssetReader(asset:asset)
        reader.timeRange = CMTimeRange(start:.zero,duration:CMTime(seconds:20,preferredTimescale:600))
        let settings:[String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM, AVLinearPCMIsFloatKey:true,
                                     AVLinearPCMBitDepthKey:32, AVLinearPCMIsNonInterleaved:false]
        let output = AVAssetReaderTrackOutput(track:track,outputSettings:settings)
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }
        defer { reader.cancelReading() }
        var peaks:[Double] = []
        while !Task.isCancelled, let sample = output.copyNextSampleBuffer() {
            guard let buffer = CMSampleBufferGetDataBuffer(sample) else { continue }
            let bytes = CMBlockBufferGetDataLength(buffer)
            guard bytes >= 4, bytes.isMultiple(of:4) else { continue }
            var floats = [Float](repeating:0,count:bytes/4)
            let status = floats.withUnsafeMutableBytes { raw in
                CMBlockBufferCopyDataBytes(buffer,atOffset:0,dataLength:bytes,destination:raw.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else { continue }
            peaks.append(Double(floats.reduce(Float.zero) { max($0,abs($1)) }))
        }
        guard !peaks.isEmpty, !Task.isCancelled else { return [] }
        return (0..<60).map { i in
            let start = i*peaks.count/60
            let end = min(peaks.count,max(start+1,(i+1)*peaks.count/60))
            return min(1,sqrt(peaks[start..<end].max() ?? 0))
        }
    } catch { return [] }
}

struct ImportProgressPanel:View {
    let url:URL
    let stage:String
    @State private var started = Date()
    @State private var envelope:[Double] = []
    var body:some View {
        VStack(spacing:14) {
            Text("Новая запись").font(.title2.bold())
            Text(url.lastPathComponent).lineLimit(2).multilineTextAlignment(.center)
            Text(stage).foregroundStyle(.secondary)
            TimelineView(.periodic(from:started,by:1)) { clock in
                let seconds = max(0,Int(clock.date.timeIntervalSince(started)))
                Text(String(format:"%02d:%02d",seconds/60,seconds%60))
                    .font(.system(size:48,weight:.medium,design:.rounded)).monospacedDigit()
                    .accessibilityLabel("Время обработки").accessibilityValue("\(seconds) секунд")
            }
            if !envelope.isEmpty {
                Canvas { context,size in
                    let step = size.width/CGFloat(envelope.count)
                    for (index,value) in envelope.enumerated() {
                        let height = max(2,size.height*value)
                        let rect = CGRect(x:CGFloat(index)*step,y:(size.height-height)/2,width:max(1,step*0.55),height:height)
                        context.fill(Path(roundedRect:rect,cornerRadius:step/3),with:.foreground)
                    }
                }.frame(height:52).accessibilityLabel("Звуковая волна файла")
            }
            ProgressView().controlSize(.small)
        }.padding(24)
        #if os(macOS)
        .frame(minWidth:390,minHeight:260)
        #endif
        .interactiveDismissDisabled()
        .task(id:url) { envelope = await fileEnvelope(url) }
    }
}
#endif
