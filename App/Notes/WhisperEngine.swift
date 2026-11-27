import AVFoundation
import whisper

enum WhisperEngine {
    static func read(_ url: URL) throws -> [Float] {
        let track = try AVAudioFile(forReading: url)
        let input = track.processingFormat
        guard let output = AVAudioFormat(commonFormat:.pcmFormatFloat32, sampleRate:16000, channels:1, interleaved:false),
              let converter = AVAudioConverter(from:input,to:output),
              let dest = AVAudioPCMBuffer(pcmFormat:output,frameCapacity:8192) else { throw NoteError("Формат аудио не поддерживается.") }
        var samples = [Float]()
        var readError: Error?
        var conversionError: NSError?
        while true {
            let status = converter.convert(to:dest,error:&conversionError) { requested, state in
                guard track.framePosition < track.length else { state.pointee = .endOfStream; return nil }
                guard let buf = AVAudioPCMBuffer(pcmFormat:input,frameCapacity:requested) else { state.pointee = .endOfStream; return nil }
                do { try track.read(into:buf,frameCount:AVAudioFrameCount(min(Int64(requested),track.length - track.framePosition))) } catch { readError = error }
                if buf.frameLength == 0 || readError != nil { state.pointee = .endOfStream; return nil }
                state.pointee = .haveData
                return buf
            }
            if let readError { throw readError }
            if status == .error { throw conversionError ?? NoteError("Ошибка преобразования аудио.") as NSError }
            if let channel = dest.floatChannelData?[0] {
                samples.append(contentsOf:UnsafeBufferPointer(start:channel,count:Int(dest.frameLength)))
            }
            if status == .endOfStream { break }
        }
        return samples
    }

    static func transcribe(_ url: URL) throws -> String {
        let samples = try read(url)
        guard !samples.isEmpty else { throw NoteError("Пустая аудиозапись.") }
        guard let model = Bundle.main.url(forResource:"ggml-small-q5_1",withExtension:"bin") else { throw NoteError("Нет модели Whisper в пакете приложения.") }
        var options = whisper_context_default_params()
        #if targetEnvironment(simulator)
        options.use_gpu = false
        #endif
        guard let context = whisper_init_from_file_with_params(model.path,options) else { throw NoteError("Не удалось загрузить Whisper.") }
        defer { whisper_free(context) }
        var params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        params.language = nil
        params.n_threads = Int32(min(4,ProcessInfo.processInfo.activeProcessorCount))
        params.print_progress = false
        params.print_realtime = false
        params.no_context = true
        let status = samples.withUnsafeBufferPointer { whisper_full(context,params,$0.baseAddress,Int32($0.count)) }
        guard status == 0 else { throw NoteError("Ошибка распознавания. Аудио сохранено.") }
        let text = (0..<whisper_full_n_segments(context)).compactMap { whisper_full_get_segment_text(context,$0).map { String(cString:$0) } }.joined().trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else { throw NoteError("Whisper не обнаружил речь.") }
        return text
    }

    static func importAudio(_ url:URL, to dest:URL) async throws {
        let asset = AVURLAsset(url:url)
        guard let exporter = AVAssetExportSession(asset:asset,presetName:AVAssetExportPresetAppleM4A) else { throw NoteError("Не удалось извлечь аудиодорожку.") }
        try await exporter.export(to:dest,as:.m4a)
    }
}
