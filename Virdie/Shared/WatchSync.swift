//
//  WatchSync.swift
//  Virdie — Shared (iOS 앱, watchOS 앱. 위젯 타깃에는 넣지 마세요)
//
//  WatchConnectivity로 진행 중 라운드를 통째로 주고받습니다(18홀이라 작음).
//  - updateApplicationContext: 마지막 상태만 보관 → 상대가 꺼져 있어도 다음 실행 때 반영
//  - sendMessage: 상대가 깨어 있으면 즉시 전달 (워치 → 아이폰은 아이폰 앱을 백그라운드에서 깨움)
//

import Foundation
import SwiftData

#if canImport(WatchConnectivity)
import WatchConnectivity
#if os(iOS)
import WidgetKit
#endif

@MainActor
final class WatchSync: NSObject {
    static let shared = WatchSync()

    private var container: ModelContainer?

    func start(container: ModelContainer) {
        self.container = container
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ round: Round) {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated,
              let data = try? JSONEncoder().encode(RoundPayload(round)) else { return }
        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { return }
        #endif
        let message: [String: Any] = ["round": data]
        try? session.updateApplicationContext(message)
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil, errorHandler: nil)
        }
    }

    // MARK: 저장하지 않고 종료

    /// 라운드를 기록 없이 삭제하고 상대 기기에도 삭제를 알림
    /// - 워치: 데이터 수집 종료(센서 데이터는 남김), 운동 기록은 건강 앱에 저장하지 않음
    /// - 아이폰: Live Activity 종료, 위젯 갱신
    func discard(_ round: Round, in context: ModelContext) {
        let id = round.id
        removeLocally(round, in: context)
        sendDiscard(id)
    }

    private func sendDiscard(_ id: UUID) {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated else { return }
        #if os(iOS)
        guard session.isPaired, session.isWatchAppInstalled else { return }
        #endif
        let message: [String: Any] = ["discard": id.uuidString]
        try? session.updateApplicationContext(message)   // 남아 있던 라운드 데이터를 덮어써서 되살아나지 않게
        session.transferUserInfo(message)                // 상대가 꺼져 있어도 나중에 반드시 전달
        if session.isReachable {
            session.sendMessage(message, replyHandler: nil, errorHandler: nil)
        }
    }

    /// 상대 기기에서 삭제 알림을 받았을 때
    private func applyDiscard(_ id: UUID) {
        rememberDiscarded(id)
        guard let container, let round = try? RoundRepository.round(id: id, in: container.mainContext) else { return }
        removeLocally(round, in: container.mainContext)
    }

    private func removeLocally(_ round: Round, in context: ModelContext) {
        rememberDiscarded(round.id)
        #if os(watchOS)
        if round.isActive {
            MotionRecorder.shared.mark("discard", hole: round.currentHole?.number)
            MotionRecorder.shared.stop()
            WorkoutManager.shared.end(discard: true)
        }
        #else
        LiveActivityManager.sync(nil)
        #endif
        // 화면이 먼저 이 라운드를 놓도록 '중간 저장' 상태로 바꾼 뒤 잠시 후 삭제
        // (보고 있는 화면에서 바로 지우면 이미 지운 데이터를 읽다가 앱이 멈출 수 있음)
        round.pause()
        try? context.save()
        let id = round.id
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            if let target = try? RoundRepository.round(id: id, in: context) {
                context.delete(target)
                try? context.save()
            }
            #if os(iOS)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }

    // 삭제한 라운드 기억 → 늦게 도착한 예전 라운드 데이터로 되살아나지 않게
    private static let discardedKey = "virdie.discardedRounds"

    private func rememberDiscarded(_ id: UUID) {
        var list = UserDefaults.standard.stringArray(forKey: Self.discardedKey) ?? []
        guard !list.contains(id.uuidString) else { return }
        list.append(id.uuidString)
        UserDefaults.standard.set(Array(list.suffix(30)), forKey: Self.discardedKey)
    }

    private func isDiscarded(_ id: UUID) -> Bool {
        (UserDefaults.standard.stringArray(forKey: Self.discardedKey) ?? []).contains(id.uuidString)
    }

    /// 파일 보내기 (워치 → 아이폰: 스윙 데이터). 상대가 꺼져 있어도 나중에 전달됨
    func transferFile(_ url: URL, metadata: [String: Any]) {
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated else { return }
        session.transferFile(url, metadata: metadata)
    }

    /// 앱이 활성화될 때 호출 — 위젯에서 바꾼 값처럼 워치가 모르는 변경을 보냄
    func sendActiveRound() {
        guard let container,
              let round = try? RoundRepository.activeRound(in: container.mainContext) else { return }
        send(round)
    }

    private func apply(_ payload: RoundPayload) {
        guard let container, !isDiscarded(payload.id) else { return }
        let context = container.mainContext
        try? payload.merge(into: context)
        if let round = try? RoundRepository.round(id: payload.id, in: context),
           let onChange = RoundHooks.onChange {
            onChange(round)   // iOS: 위젯·Live Activity 갱신 (워치로 되돌려 보내도 변경이 없으면 무시됨)
        } else {
            #if os(iOS)
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }

    /// 받은 내용 처리: 삭제 알림이면 삭제, 라운드 데이터면 병합
    nonisolated private func receive(_ dictionary: [String: Any]) {
        if let text = dictionary["discard"] as? String, let id = UUID(uuidString: text) {
            Task { @MainActor in self.applyDiscard(id) }
            return
        }
        guard let payload = decode(dictionary) else { return }
        Task { @MainActor in self.apply(payload) }
    }

    nonisolated private func decode(_ dictionary: [String: Any]) -> RoundPayload? {
        guard let data = dictionary["round"] as? Data else { return nil }
        return try? JSONDecoder().decode(RoundPayload.self, from: data)
    }
}

extension WatchSync: WCSessionDelegate {
    nonisolated func session(_ session: WCSession,
                             activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        guard activationState == .activated else { return }
        Task { @MainActor in
            self.sendActiveRound()
            #if os(watchOS)
            MotionRecorder.shared.sendPending()   // 못 보낸 스윙 데이터가 남아 있으면 다시 보냄
            #endif
        }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate() // 워치를 바꿔 페어링한 경우 재활성화
    }
    #endif

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        receive(userInfo)
    }

    #if os(iOS)
    /// 워치에서 보낸 스윙 데이터 파일 받기 — 이 함수가 끝나면 원본이 지워지므로 바로 옮김
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        let folderName = file.metadata?["swingSession"] as? String ?? "unknown"
        SwingDataFiles.store(file.fileURL, sessionName: folderName)
    }
    #else
    /// 아이폰으로 전송이 끝난 파일은 워치에서 지움 (워치 저장공간 절약)
    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let url = fileTransfer.file.fileURL
        let message = error?.localizedDescription
        Task { @MainActor in MotionRecorder.shared.transferFinished(url, errorMessage: message) }
    }
    #endif
}

#if os(iOS)
extension Notification.Name {
    /// 워치에서 스윙 데이터 파일을 받았을 때 (스윙 데이터 카드 새로고침용)
    static let swingDataReceived = Notification.Name("virdie.swingDataReceived")
}

/// 아이폰에 모인 스윙 데이터 (Documents/SwingData/<라운드 폴더>/...)
nonisolated enum SwingDataFiles {
    static var root: URL {
        URL.documentsDirectory.appending(path: "SwingData", directoryHint: .isDirectory)
    }

    static func store(_ source: URL, sessionName: String) {
        let folder = root.appending(path: sessionName, directoryHint: .isDirectory)
        let destination = folder.appending(path: source.lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: source, to: destination)
            print("[스윙 데이터] 받음: \(sessionName)/\(source.lastPathComponent)")
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .swingDataReceived, object: nil)
            }
        } catch {
            print("⚠️ [스윙 데이터] 저장 실패: \(error)")
        }
    }

    /// 받은 라운드 폴더 목록 (최신순)
    static func sessions() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return urls
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    /// 전체를 zip 한 파일로 묶기 (공유용)
    static func zipAll() -> URL? {
        guard !sessions().isEmpty else { return nil }
        var result: URL?
        var coordinatorError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: root, options: [.forUploading],
                                       error: &coordinatorError) { zipURL in
            let target = FileManager.default.temporaryDirectory.appending(path: "Virdie-SwingData.zip")
            try? FileManager.default.removeItem(at: target)
            if (try? FileManager.default.copyItem(at: zipURL, to: target)) != nil { result = target }
        }
        return result
    }

    static func deleteAll() {
        try? FileManager.default.removeItem(at: root)
    }
}
#endif

#else

/// macOS(Mac에서 Canvas 미리보기용)에는 WatchConnectivity가 없으므로 아무 일도 하지 않는 대체 구현
@MainActor
final class WatchSync {
    static let shared = WatchSync()
    func start(container: ModelContainer) {}
    func send(_ round: Round) {}
    func sendActiveRound() {}
    func discard(_ round: Round, in context: ModelContext) {
        context.delete(round)
        try? context.save()
    }
}

#endif
