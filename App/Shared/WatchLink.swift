#if os(iOS) || os(watchOS)
import WatchConnectivity
import Foundation

extension Notification.Name { static let newWatchRecording = Notification.Name("WhisperSummary.NewRecording") }
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    func session(_ session:WCSession,activationDidCompleteWith activationState:WCSessionActivationState,error:Error?) {
        #if os(watchOS)
        if activationState == .activated { queueFiles() }
        #endif
    }
    #if os(iOS)
    func sessionDidBecomeInactive(_ session:WCSession) {}
    func sessionDidDeactivate(_ session:WCSession) { session.activate() }
    func session(_ session:WCSession,didReceive file:WCSessionFile) {
        guard let raw = file.metadata?["id"] as? String, let id = UUID(uuidString:raw) else { return }
        let dest = incoming.appendingPathComponent(id.uuidString+".m4a")
        do {
            try FileManager.default.createDirectory(at:incoming,withIntermediateDirectories:true)
            if !FileManager.default.fileExists(atPath:dest.path) {
                try FileManager.default.moveItem(at:file.fileURL,to:dest)
                if let timestamp = file.metadata?["date"] as? Double {
                    try? FileManager.default.setAttributes([.creationDate:Date(timeIntervalSince1970:timestamp)],ofItemAtPath:dest.path)
                }
            }
            DispatchQueue.main.async { NotificationCenter.default.post(name:.newWatchRecording,object:nil) }
            session.transferUserInfo(["saved":raw])
        } catch { NSLog("Watch audio was not persisted: %@",error.localizedDescription) }
    }
    #else
    let outbox = URL.applicationSupportDirectory.appendingPathComponent("Outbox")
    private let queue = DispatchQueue(label:"WhisperSummary.Transfer")
    func queueFiles() {
        queue.async {
            let session = WCSession.default
            guard session.activationState == .activated else { return }
            let active = Set(session.outstandingFileTransfers.map { $0.file.fileURL.lastPathComponent })
            let files = (try? FileManager.default.contentsOfDirectory(at:self.outbox,includingPropertiesForKeys:[.creationDateKey])) ?? []
            for file in files where file.pathExtension == "m4a" && !active.contains(file.lastPathComponent) {
                let date = (try? file.resourceValues(forKeys:[.creationDateKey]).creationDate) ?? Date()
                session.transferFile(file,metadata:["id":file.deletingPathExtension().lastPathComponent,"date":date.timeIntervalSince1970])
            }
        }
    }
    func session(_ session:WCSession,didReceiveUserInfo info:[String:Any]) {
        guard let raw = info["saved"] as? String, let id = UUID(uuidString:raw) else { return }
        try? FileManager.default.removeItem(at:outbox.appendingPathComponent(id.uuidString+".m4a"))
        DispatchQueue.main.async { NotificationCenter.default.post(name:.newWatchRecording,object:nil) }
    }
    #endif
}
#endif
