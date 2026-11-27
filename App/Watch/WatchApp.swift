import SwiftUI
import AppIntents

@MainActor final class WatchDesk: ObservableObject {
    static let shared = WatchDesk()
    let recorder = Recorder()
    @Published var pending = 0
    @Published var problem = ""
    let staging = URL.applicationSupportDirectory.appendingPathComponent("Recording")
    func recover() throws {
        guard !recorder.active && !recorder.requesting else { return }
        let box = WatchLink.shared.outbox
        try FileManager.default.createDirectory(at:box,withIntermediateDirectories:true)
        for url in (try? FileManager.default.contentsOfDirectory(at:staging,includingPropertiesForKeys:nil)) ?? [] where url.pathExtension == "m4a" {
            try FileManager.default.moveItem(at:url,to:box.appendingPathComponent(url.lastPathComponent))
        }
        pending = (try FileManager.default.contentsOfDirectory(atPath:box.path)).count
        WatchLink.shared.queueFiles()
    }
    func toggle() async throws {
        if recorder.active { _ = recorder.stop(); try recover() }
        else { try await recorder.start(in:staging) }
        objectWillChange.send()
    }
}
struct CaptureIntent: AppIntent {
    static var title: LocalizedStringResource = "Начать голосовую заметку"
    static var openAppWhenRun = true
    @MainActor func perform() async throws -> some IntentResult {
        let desk = WatchDesk.shared
        if !desk.recorder.active { try await desk.toggle() }
        return .result()
    }
}
struct WatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent:CaptureIntent(),phrases:["Начать запись в \(.applicationName)","Record a note with \(.applicationName)"],shortTitle:"Записать заметку",systemImageName:"mic.fill")
    }
}
@main struct WatchApp: App {
    @StateObject var desk = WatchDesk.shared
    @Environment(\.scenePhase) var phase
    var body: some Scene { WindowGroup {
        Group {
        if desk.recorder.active {
            RecordingPanel(reading:desk.recorder.microphoneReading) {
                Task { do { if desk.recorder.active { try await desk.toggle() } } catch { desk.problem = error.localizedDescription } }
            }
        } else {
        VStack(spacing:12) {
            Text(desk.recorder.active ? "Идёт запись" : "Whisper Summary").font(.headline)
            Button { Task { do { try await desk.toggle() } catch { desk.problem = error.localizedDescription } } } label:{
                Image(systemName:desk.recorder.active ? "stop.fill" : "mic.fill").font(.title).frame(width:58,height:58)
            }.buttonStyle(.borderedProminent).tint(desk.recorder.active ? .red : .indigo)
                .accessibilityLabel(desk.recorder.active ? "Завершить запись" : "Начать запись")
            if desk.pending > 0 { Text("Ожидают передачи: \(desk.pending)").font(.caption2) }
            if !desk.problem.isEmpty { Text(desk.problem).font(.caption2) }
        } } }.task { WatchLink.shared.start(); try? desk.recover() }
        .onChange(of:phase) { if phase == .active { try? desk.recover() } }
        .onReceive(NotificationCenter.default.publisher(for:.newWatchRecording)) { _ in try? desk.recover() }
    } }
}
