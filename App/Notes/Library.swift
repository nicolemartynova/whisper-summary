import Foundation
import SwiftData
import SwiftUI

@Model final class Note {
    var id = UUID()
    var created = Date()
    var name = "Голосовая запись"
    var text = ""
    var summary = ""
    var deletedAt:Date?
    var instruction = "Выдели основные мысли, решения и задачи."
    @Attribute(.externalStorage) var audio: Data?
    init(id:UUID, date:Date, title:String, audio:Data) {
        self.id = id; created = date; name = title; self.audio = audio
    }
}
let incoming = URL.applicationSupportDirectory.appendingPathComponent("Incoming",isDirectory:true)

@MainActor final class Library: ObservableObject {
    @Published var importURL: URL?
    @Published var importStage = ""
    @Published var busy = false
    @Published var message = ""
    @Published var selected: UUID?
    private var needsAnotherPass = false
    private var context: ModelContext?
    func attach(_ context:ModelContext) { self.context = context }
    func processIncoming() async {
        guard let context else { return }
        if busy { needsAnotherPass = true; return }
        busy = true
        defer {
            busy = false
            if needsAnotherPass { needsAnotherPass = false; Task { await processIncoming() } }
        }
        let files = (try? FileManager.default.contentsOfDirectory(at:incoming,includingPropertiesForKeys:[.creationDateKey])) ?? []
        for file in files where file.pathExtension == "m4a" {
            let id = UUID(uuidString:file.deletingPathExtension().lastPathComponent) ?? UUID()
            do {
                let query = FetchDescriptor<Note>(predicate:#Predicate { $0.id == id })
                let note: Note
                if let saved = try context.fetch(query).first { note = saved }
                else {
                    let date = try file.resourceValues(forKeys:[.creationDateKey]).creationDate ?? Date()
                    let name = (try? String(contentsOf:file.appendingPathExtension("title"),encoding:.utf8)) ?? "Голосовая запись"
                    note = try Note(id:id,date:date,title:name,audio:Data(contentsOf:file))
                    context.insert(note)
                    try context.save()
                }
                if note.deletedAt != nil { try FileManager.default.removeItem(at:file); continue }
                selected = id
                if note.text.isEmpty { note.text = try await Task.detached { try WhisperEngine.transcribe(file) }.value }
                try context.save()
                try FileManager.default.removeItem(at:file)
                try? FileManager.default.removeItem(at:file.appendingPathExtension("title"))
            } catch { message = error.localizedDescription }
        }
    }
    func importFile(_ url:URL) async {
        guard !busy else { return }
        busy = true
        importURL = url
        importStage = "Подготавливаю аудио…"
        defer { importURL = nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try FileManager.default.createDirectory(at:incoming,withIntermediateDirectories:true)
            let dest = incoming.appendingPathComponent(UUID().uuidString+".m4a")
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".m4a")
            defer { try? FileManager.default.removeItem(at:temp) }
            try await WhisperEngine.importAudio(url,to:temp)
            try url.deletingPathExtension().lastPathComponent.write(to:dest.appendingPathExtension("title"),atomically:true,encoding:.utf8)
            try FileManager.default.moveItem(at:temp,to:dest)
        } catch { message = error.localizedDescription }
        importStage = "Расшифровываю запись…"
        busy = false
        await processIncoming()
    }
}
