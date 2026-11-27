import AVFoundation
import SwiftUI

struct NoteError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor final class Recorder: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var requesting = false
    private var recorder: AVAudioRecorder?
    func microphoneReading() -> MicrophoneReading { MicrophoneReading(recorder) }
    func start(in folder: URL) async throws {
        guard !active, !requesting else { return }
        requesting = true
        defer { requesting = false }
        #if os(macOS)
        let granted: Bool
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: granted = true
        case .notDetermined: granted = await AVCaptureDevice.requestAccess(for: .audio)
        default: granted = false
        }
        #else
        let granted: Bool
        switch AVAudioApplication.shared.recordPermission {
        case .granted: granted = true
        case .undetermined: granted = await AVAudioApplication.requestRecordPermission()
        default: granted = false
        }
        #endif
        guard granted else { throw NoteError("Разреши доступ к микрофону в настройках устройства.") }
        #if !os(macOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default)
        try session.setActive(true)
        #endif
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(UUID().uuidString + ".m4a")
        let rec = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 24000, AVEncoderBitRateKey: 32000])
        rec.isMeteringEnabled = true
        guard rec.record() else { throw NoteError("Не удалось начать запись.") }
        recorder = rec
        active = true
    }
    func stop() -> URL? {
        guard let rec = recorder else { return nil }
        rec.stop()
        recorder = nil
        active = false
        #if !os(macOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        return rec.url
    }
}
