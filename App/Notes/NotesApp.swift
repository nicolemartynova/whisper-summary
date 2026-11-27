import SwiftUI
import SwiftData
import AVFoundation
import UniformTypeIdentifiers
import QuickLook
import CloudKit

@main struct NotesApp: App {
    @AppStorage("cloud") var cloud = false
    var body: some Scene { WindowGroup { Root(cloud:cloud).id(cloud) } }
}
struct Root:View {
    let cloud:Bool
    @State var container:ModelContainer?
    @State var error = ""
    @AppStorage("cloud") var preference = false
    var body:some View {
        Group {
            if let container { Home().tint(.indigo).modelContainer(container) }
            else if error.isEmpty { ProgressView() }
            else { VStack { Text(error); if cloud { Button("Открыть локально") { preference = false } } } }
        }.task {
            do {
                if cloud {
                    let account = try await CKContainer(identifier:"iCloud.org.example.WhisperSummary").accountStatus()
                    switch account {
                    case .available: break
                    case .noAccount: throw NoteError("Войди в Аккаунт Apple в настройках устройства и открой iCloud.")
                    case .restricted: throw NoteError("Доступ к iCloud ограничен в настройках устройства.")
                    default: throw NoteError("Не удалось проверить iCloud. Проверь соединение и попробуй ещё раз.")
                    }
                }
                let config = ModelConfiguration("Notes",cloudKitDatabase:cloud ? .private("iCloud.org.example.WhisperSummary") : .none)
                container = try ModelContainer(for:Note.self,configurations:config)
            } catch { self.error = error.localizedDescription }
        }
    }
}
struct Home:View {
    @Query(sort:\Note.created,order:.reverse) var notes:[Note]
    @Environment(\.modelContext) var context
    @Environment(\.scenePhase) var phase
    @StateObject var library = Library()
    @StateObject var recorder = Recorder()
    @State var query = ""
    @State var trash = false
    @State var deleting: Note?
    @State var byDay = false
    @State var day = Date()
    @State var importing = false
    @AppStorage("libraryAccountChoiceMade") var choseAccount = false
    @AppStorage("cloud") var syncEnabled = false
    @State var settings = false
    @StateObject var questions = QuestionSession()
    @State var noteQuestions = QuestionSession()
    @State var questionScope: QuestionScope?
    @State var questionNoteID:UUID?
    @State var compactColumn = NavigationSplitViewColumn.sidebar
    @State var citation: SourceAnswer?
    @AppStorage("hermesURL") var questionEndpoint = ""
    let staging = URL.applicationSupportDirectory.appendingPathComponent("Recording")
    var filtered:[Note] {
        notes.filter { n in
            ((n.deletedAt != nil) == trash) && (!byDay || Calendar.current.isDate(n.created,inSameDayAs:day)) && query.split(whereSeparator:{$0.isWhitespace}).allSatisfy { w in
                n.name.localizedCaseInsensitiveContains(String(w)) || n.text.localizedCaseInsensitiveContains(String(w))
            }
        }
    }
    var body:some View {
        NavigationSplitView(preferredCompactColumn:$compactColumn) {
            List(selection:$library.selected) {
                Section {
                    Button { Task { await capture() } } label:{
                        Label("Начать запись",systemImage:"mic.fill").frame(maxWidth:.infinity).padding(.vertical,3)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                    Button { importing = true } label:{
                        VStack(spacing:6) {
                            Image(systemName:"square.and.arrow.down").font(.title2)
                            Text("Выбрать файл").font(.headline)
                            Text("Аудио или видео").font(.caption).foregroundStyle(.secondary)
                        }.frame(maxWidth:.infinity).padding(.vertical,10)
                        .background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:12))
                    }.buttonStyle(.plain).accessibilityLabel("Импорт аудио или видео")
                }.disabled(library.busy || recorder.requesting || recorder.active).listRowSeparator(.hidden)
                Section {
                    HStack {
                        Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                        TextField("Поиск по всем записям",text:$query).textFieldStyle(.plain)
                        if !query.isEmpty {
                            Button { query = "" } label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).accessibilityLabel("Очистить поиск")
                        }
                    }
                    Toggle("По дате",isOn:$byDay)
                    if byDay { DatePicker("Дата записи",selection:$day,displayedComponents:.date) }
                    Button("Спросить по всем записям",systemImage:"text.bubble") { questions.useHermes = true; questionScope = .library }
                }
                Section(trash ? "Недавно удалённые" : "Записи") {
                    ForEach(filtered) { n in
                        NavigationLink(value:n.id) { VStack(alignment:.leading,spacing:4){
                            Text(n.name).font(.headline)
                            Text(n.created.formatted(date:.numeric,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                            if !query.isEmpty { Text(n.text).font(.caption).lineLimit(2) }
                        } }
                    }
                    if filtered.isEmpty { Text(query.isEmpty ? "Пока пусто" : "Совпадений нет").foregroundStyle(.secondary) }
                }
            }.navigationTitle(trash ? "Недавно удалённые" : "Мои записи")
            .toolbar {
                if trash { Button("Мои записи") { trash = false; library.selected = nil } }
                Button { settings = true } label:{ Image(systemName:"gearshape") }.accessibilityLabel("Настройки").disabled(recorder.active || library.busy)
            }
        } detail: {
            if let n = notes.first(where:{$0.id == library.selected && ($0.deletedAt != nil) == trash}) {
                if trash {
                    VStack(spacing:16) {
                        Text(n.name).font(.title)
                        Button("Восстановить") { n.deletedAt = nil; do { try context.save(); trash = false } catch { context.rollback(); library.message = error.localizedDescription } }
                        Button("Удалить навсегда",role:.destructive) { deleting = n }
                    }
                } else {
                    Detail(note:n,library:library,citation:$citation,configureHermes:{settings = true},askAboutNote:{
                        if questionNoteID != n.id { noteQuestions.cancel(); noteQuestions = QuestionSession() }
                        questionNoteID = n.id; noteQuestions.useHermes = true; questionScope = .record(n.id)
                    }).id(n.id).toolbar {
                        Button(role:.destructive) { deleting = n } label:{ Image(systemName:"trash") }.accessibilityLabel("Удалить запись").disabled(library.busy)
                    }
                }
            }
            else { ContentUnavailableView("Голосовые заметки",systemImage:"waveform",description:Text("Запиши голос или выбери аудио или видео.")) }
        }.safeAreaInset(edge:.bottom) { if library.busy { ProgressView("Расшифровываю…").padding(6) } }
        .task {
            library.attach(context)
            #if os(iOS)
            WatchLink.shared.start()
            #endif
            await recover()
        }
        .onChange(of:phase) { if phase == .active { Task { await recover() } } }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for:.newWatchRecording)) { _ in Task { await library.processIncoming() } }
        #endif
        .alert(trash ? "Удалить навсегда?" : "Удалить запись?",isPresented:Binding(get:{deleting != nil},set:{if !$0 {deleting=nil}}),presenting:deleting) { n in
            Button(trash ? "Удалить навсегда" : "Удалить",role:.destructive) {
                do {
                    if n.deletedAt == nil { n.deletedAt = Date() } else {
                        let exports = URL.documentsDirectory.appendingPathComponent("Записи").appendingPathComponent(n.id.uuidString)
                        if FileManager.default.fileExists(atPath:exports.path) { try FileManager.default.removeItem(at:exports) }
                        context.delete(n)
                    }
                    try context.save(); library.selected = nil
                } catch { context.rollback(); library.message = error.localizedDescription }
            }
            Button("Отмена",role:.cancel) {}
        } message:{ n in Text("«" + n.name + "». " + (trash ? "Аудио, расшифровка и конспект будут удалены из библиотеки." : "Запись можно вернуть из раздела «Недавно удалённые».")) }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.audio,.movie]) { result in
            if case .success(let url) = result { Task { await importMedia(url) } }
        }
        .dropDestination(for:URL.self) { urls,_ in
            guard !library.busy, !recorder.active, let url = urls.first, urls.count == 1 else { return false }
            Task { await importMedia(url) }
            return true
        }
        .sheet(isPresented:Binding(get:{library.importURL != nil},set:{_ in})) {
            if let file = library.importURL { ImportProgressPanel(url:file,stage:library.importStage) }
        }.sheet(isPresented:Binding(get:{recorder.active},set:{_ in})) {
            RecordingPanel(reading:recorder.microphoneReading) { Task { if recorder.active { await capture() } } }
        }.sheet(item:$questionScope) { scope in
            QuestionsView(session:scope.noteID == nil ? questions : noteQuestions,sources:notes.filter { $0.deletedAt == nil && !$0.text.isEmpty && (scope.noteID == nil || $0.id == scope.noteID) }.map { QuestionSource(id:$0.id,title:$0.name,date:$0.created,text:$0.text) },scopeTitle:scope.noteID != nil ? "Только эта запись · " + (notes.first { $0.id == scope.noteID }?.name ?? "") : "Все записи",destination:Summary.destination(questionEndpoint),ask:{ prompt,text in
                try await Summary.ask(endpoint:questionEndpoint,instruction:prompt,text:text,humanize:false)
            },openSource:{ hit in
                trash = false; query = ""; byDay = false; library.selected = hit.source.id; citation = hit; compactColumn = .detail
            })
        }.sheet(isPresented:$settings) { Preferences(showTrash:{ settings = false; trash = true; query = ""; byDay = false; library.selected = nil; compactColumn = .sidebar }) }
        .alert("Подключить библиотеку iCloud?",isPresented:Binding(get:{ !choseAccount && !syncEnabled },set:{ if !$0 { choseAccount = true } })) {
            Button("Использовать iCloud") { choseAccount = true; syncEnabled = true }
            Button("Оставить на устройстве",role:.cancel) { choseAccount = true }
        } message:{ Text("Существующие и новые записи этой библиотеки появятся на устройствах с тем же Аккаунтом Apple, где включена синхронизация Whisper Summary.") }
        .alert("Whisper Summary",isPresented:Binding(get:{!library.message.isEmpty},set:{if !$0 {library.message=""}})) { Button("Закрыть"){library.message=""} } message:{Text(library.message)}
    }
    func importMedia(_ url:URL) async {
        guard !library.busy, !recorder.active, !recorder.requesting else { return }
        query = ""; byDay = false; trash = false
        await library.importFile(url)
        if library.selected != nil { compactColumn = .detail }
    }
    func recover() async {
        guard !recorder.active && !recorder.requesting else { return }
        do {
            try FileManager.default.createDirectory(at:incoming,withIntermediateDirectories:true)
            for u in (try? FileManager.default.contentsOfDirectory(at:staging,includingPropertiesForKeys:nil)) ?? [] where u.pathExtension == "m4a" {
                try FileManager.default.moveItem(at:u,to:incoming.appendingPathComponent(u.lastPathComponent))
            }
            await library.processIncoming()
        } catch { library.message = error.localizedDescription }
    }
    func capture() async {
        if recorder.active {
            guard let finished = recorder.stop() else { return }
            query = ""; byDay = false; trash = false
            await recover()
            if let id = UUID(uuidString:finished.deletingPathExtension().lastPathComponent) {
                library.selected = id; compactColumn = .detail
            }
        }
        else { do { try await recorder.start(in:staging) } catch { library.message = error.localizedDescription } }
    }
}
struct Detail:View {
    @Bindable var note:Note
    @ObservedObject var library:Library
    @Binding var citation:SourceAnswer?
    let configureHermes: () -> Void
    let askAboutNote: () -> Void
    @State var selection:TextSelection?
    @State var player:AVAudioPlayer?
    @State var playbackTime = 0.0
    @State var playing = false
    @State var filePreview:URL?
    var clockLabel:String { [playbackTime,player?.duration ?? 0].map { String(format:"%d:%02d",Int($0)/60,Int($0)%60) }.joined(separator:" / ") }
    @State var showAnswer = false
    @State var asking = false
    @State var matchRanges = [NSRange]()
    @State var activeMatch = 0
    @State var folder:URL?
    @AppStorage("hermesURL") var endpoint = ""
    @AppStorage("humanizer") var humanize = false
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                TextField("Название",text:$note.name).font(.title.bold())
                Text(note.created.formatted(date:.long,time:.shortened)).foregroundStyle(.secondary)
                HStack(spacing:10) {
                    Button {
                        guard let player else { return }
                        if player.isPlaying { player.pause() } else { if player.currentTime >= player.duration { player.currentTime = 0 }; player.play() }
                        playing = player.isPlaying
                    } label:{ Image(systemName:playing ? "pause.fill" : "play.fill") }
                    .accessibilityLabel(playing ? "Пауза" : "Слушать запись")
                    Slider(value:Binding(get:{playbackTime},set:{playbackTime = $0; player?.currentTime = $0}),in:0...max(0.01,player?.duration ?? 0)).accessibilityLabel("Позиция воспроизведения")
                    Text(clockLabel).font(.caption.monospacedDigit())
                }.disabled(player == nil)
                FindInRecording(text:note.text,onMatch:{ ranges, index in matchRanges = ranges; activeMatch = index; if !ranges.isEmpty { showAnswer = false } },ask:askAboutNote)
                Picker("Текст",selection:$showAnswer) { Text("Расшифровка").tag(false); Text("Конспект").tag(true) }.pickerStyle(.segmented)
                if showAnswer { TextEditor(text:$note.summary).frame(minHeight:160) }
                else if !matchRanges.isEmpty { HighlightedTranscript(text:note.text,ranges:matchRanges,active:activeMatch).frame(height:220) }
                else { TextEditor(text:$note.text,selection:$selection).frame(minHeight:160) }
                if !note.text.isEmpty {
                    Divider()
                    Text("Поручение для Hermes").font(.headline)
                    InstructionEditor(instruction:$note.instruction)
                    Toggle("Humanizer",isOn:$humanize)
                    Text("Убирает канцелярит и повторы, чтобы конспект звучал естественнее.").font(.caption).foregroundStyle(.secondary)
                    if Summary.destination(endpoint).isEmpty { Button("Подключить Hermes",action:configureHermes) }
                    else { Button(asking ? "Hermes обрабатывает…" : "Отправить в Hermes") { Task { await send() } }.buttonStyle(.borderedProminent).disabled(asking) }
                } else if !library.busy { Button("Повторить расшифровку") { Task { await library.processIncoming() } } }
                VStack(alignment:.leading,spacing:8) {
                    ShareLink(item:note.name + "\n\n" + (showAnswer ? note.summary : note.text)) { Label("Экспортировать в Заметки",systemImage:"note.text") }.disabled((showAnswer ? note.summary : note.text).isEmpty)
                    Text("В меню выбери «Заметки» и сохрани " + (showAnswer ? "конспект." : "расшифровку.")).font(.caption).foregroundStyle(.secondary)
                    ShareLink("Поделиться текстом",item:showAnswer ? note.summary : note.text)
                    if let folder { ShareLink("Аудио M4A",item:folder.appendingPathComponent("Аудио.m4a")) }
                }
                #if os(macOS)
                Button("Перейти к файлу",systemImage:"folder") { do { let dir = try export(); NSWorkspace.shared.open(dir) } catch { library.message = error.localizedDescription } }
                #else
                Button("Перейти к файлу",systemImage:"doc.text") {
                    do { let dir = try export(); filePreview = dir.appendingPathComponent(showAnswer && !note.summary.isEmpty ? "Конспект.txt" : "Расшифровка.txt") }
                    catch { library.message = error.localizedDescription }
                }
                #endif
            }.padding()
        }.task {
            folder = try? export()
            if let audio = note.audio { do { player = try AVAudioPlayer(data:audio); player?.prepareToPlay() } catch { library.message = error.localizedDescription } }
        }.quickLookPreview($filePreview)
        .onReceive(Timer.publish(every:0.3,on:.main,in:.common).autoconnect()) { _ in
            guard playing,let player else { return }
            playing = player.isPlaying; playbackTime = playing ? player.currentTime : player.duration
        }
        .task(id:citation?.id) {
            guard let hit = citation, hit.source.id == note.id else { return }
            showAnswer = false
            await Task.yield()
            if let range = (note.text == hit.source.text ? hit.range : note.text.range(of:hit.quote)) { selection = TextSelection(range:range) }
            else { library.message = "Текст этой цитаты изменился после поиска." }
            citation = nil
        }
        .onDisappear { player?.stop() }

    }
    func export() throws -> URL {
        let dir = URL.documentsDirectory.appendingPathComponent("Записи").appendingPathComponent(note.id.uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let audio = dir.appendingPathComponent("Аудио.m4a")
        if !FileManager.default.fileExists(atPath:audio.path) { try note.audio?.write(to:audio,options:.atomic) }
        try note.text.write(to:dir.appendingPathComponent("Расшифровка.txt"),atomically:true,encoding:.utf8)
        if !note.summary.isEmpty { try note.summary.write(to:dir.appendingPathComponent("Конспект.txt"),atomically:true,encoding:.utf8) }
        return dir
    }
    func send() async {
        guard !asking else { return }
        asking = true; defer { asking = false }
        do { note.summary = try await Summary.ask(endpoint:endpoint,instruction:note.instruction,text:note.text,humanize:humanize); showAnswer = true }
        catch { library.message = error.localizedDescription }
    }
}
private struct PromptTemplate: Codable, Identifiable {
    let id: UUID
    let name: String
    let prompt: String
}

private struct InstructionEditor: View {
    @Binding var instruction: String
    @AppStorage("hermesPromptTemplates") private var data = Data()
    @State private var naming = false
    @State private var name = ""
    private var templates: [PromptTemplate] {
        (try? JSONDecoder().decode([PromptTemplate].self, from: data)) ?? []
    }
    var body: some View {
        VStack(alignment: .leading) {
            Menu("Шаблоны поручений") {
                Button("Краткий конспект") { instruction = "Выдели основные мысли и выводы записи." }
                Button("Договорённости и сроки") { instruction = "Перечисли договорённости. Для каждой укажи исполнителя и срок, если они названы." }
                ForEach(templates) { item in
                    Button(item.name) { instruction = item.prompt }
                }
                Divider()
                Button("Написать своё") { instruction = "" }
            }
            TextField("Что сделать с расшифровкой?", text: $instruction, axis: .vertical).textFieldStyle(.roundedBorder)
            DictationButton(title:"Надиктовать поручение",text:$instruction)
            Button("Сохранить как шаблон") { name = ""; naming = true }
                .disabled(instruction.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
        }.alert("Новый шаблон", isPresented: $naming) {
            TextField("Название шаблона", text: $name)
            Button("Сохранить") {
                let title = name.trimmingCharacters(in:.whitespacesAndNewlines)
                if let encoded = try? JSONEncoder().encode(templates + [PromptTemplate(id: UUID(), name: title, prompt: instruction)]) { data = encoded }
            }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            Button("Отмена", role:.cancel) {}
        }
    }
}

struct Preferences:View {
    let showTrash: () -> Void
    @Environment(\.dismiss) var dismiss
    @AppStorage("cloud") var cloud = false
    @AppStorage("hermesURL") var address = ""
    @State var draft = ""
    @State var key = ""
    @State var serverGuide = false
    @State var loggingIn = false
    @State var message = ""
    var body:some View { Form {
        Section("Библиотека") {
            Toggle("Синхронизировать записи через iCloud",isOn:$cloud)
            Text("На новом устройстве войди в тот же Аккаунт Apple в системных настройках и включи этот переключатель. Записи появятся после синхронизации.").font(.caption)
            Button("Недавно удалённые", systemImage:"trash", action:showTrash)
        }
        #if os(macOS)
        if LocalHermes.available {
            Section("Hermes на этом Mac") {
                Text("Используется установленный Hermes и его текущий вход в OpenAI.").font(.caption)
                Button(loggingIn ? "Ожидаю входа…" : "Войти через браузер") {
                    loggingIn = true; message = "Получаю код…"
                    Task {
                        defer { loggingIn = false }
                        do { try await LocalHermes.login { message = $0 } } catch { message = error.localizedDescription }
                    }
                }.disabled(loggingIn)
            }
        }
        #endif
        if Summary.destination("") == "" {
        Section("Свой сервер Hermes · по желанию") {
            TextField("HTTPS-адрес сервера",text:$draft)
            SecureField("Ключ сервера",text:$key)
            DisclosureGroup("Как подключить сервер") {
                Text("1. Получи у владельца Hermes базовый HTTPS-адрес и ключ сервера.").padding(.bottom, 3)
                Text("2. Вставь адрес без /v1/chat/completions и ключ без слова Bearer. Нажми «Готово».").padding(.bottom, 3)
                Text("3. Открой запись с расшифровкой, выбери поручение и нажми «Отправить в Hermes». Ответ появится в конспекте.")
            }
            Text("Аудио распознаётся на устройстве. Кнопка «Отправить в Hermes» отправляет поручение и расшифровку на твой сервер.").font(.caption)
        }
        }
        Section("Инструкции") {
            Button("Как создать свой сервер Hermes с нуля") { serverGuide = true }
        }
        if !message.isEmpty { Text(message).textSelection(.enabled) }
        Button("Готово") {
            do {
                let new = draft.trimmingCharacters(in:.whitespacesAndNewlines)
                if !new.isEmpty { guard let u = URL(string:new),u.scheme == "https",u.host != nil,u.user == nil,u.password == nil else { throw NoteError("Введи HTTPS-адрес сервера.") }; try Secrets.save(key,for:new) }
                if new != address { try Secrets.save("",for:address) }
                address = new; dismiss()
            } catch { message = error.localizedDescription }
        }
    }.formStyle(.grouped).padding().sheet(isPresented:$serverGuide) {
        VStack(alignment:.trailing) {
            Button("Закрыть") { serverGuide = false }
            ScrollView {
                Text(Bundle.main.url(forResource:"HermesServer",withExtension:"txt").flatMap { try? String(contentsOf:$0,encoding:.utf8) } ?? "Не удалось открыть инструкцию.").textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding()
        #if os(macOS)
        .frame(minWidth:580,minHeight:460)
        #endif
    }.onAppear{draft = address; key = Secrets.token(for:address)}.onChange(of:draft) { if draft != address { key="" } }
    }
}
