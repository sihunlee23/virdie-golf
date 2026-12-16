//
//  FirebaseSync.swift
//  Virdie iOS 앱 타깃 — "같이 치기" (초대코드로 같은 게임을 함께 기록)
//
//  Firebase 패키지(FirebaseAuth, FirebaseFirestore)를 추가하기 전에는 아래 #else 쪽
//  빈 구현이 쓰여서 앱이 그대로 빌드됩니다. 패키지를 추가하면 자동으로 실제 동기화가 켜집니다.
//
//  Firestore 구조 (보안 규칙: Firebase/firestore.rules)
//    codes/{초대코드}            gameId, leaderUID — 코드로 게임 찾기 (하나씩만 조회 가능)
//    games/{gameId}/members/{uid}  code — 초대코드를 아는 사람만 자기 자신을 추가 → 멤버만 게임을 읽음
//    games/{gameId}
//      code, courseName, pars[], strokeIndexes[], leaderUID, memberUIDs[], status, createdAt
//    games/{gameId}/players/{playerId}
//      name, order, ownerUID, isGuest, holes: { "1": {s, p, t}, "2": {...} }
//      - 앱 사용자: playerId = 그 사람의 로그인 uid
//      - 리더가 대신 기록하는 동반자: isGuest = true, 무작위 ID
//
//  동기화 규칙: 홀마다 t(수정 시각)가 더 큰 쪽이 이김. 통신이 끊기면 Firestore가 기기에
//  먼저 저장했다가 연결되면 자동으로 보냅니다.
//

import Foundation
import SwiftData

enum SharedGameError: LocalizedError {
    case unavailable
    case notFound
    case notSignedIn

    var errorDescription: String? {
        switch self {
        case .unavailable: return "같이 치기 기능이 아직 연결되지 않았어요."
        case .notFound: return "초대코드에 맞는 게임을 찾지 못했어요. 코드를 다시 확인해 주세요."
        case .notSignedIn: return "로그인하지 못했어요. 인터넷 연결을 확인해 주세요."
        }
    }
}

#if canImport(FirebaseFirestore) && canImport(FirebaseAuth) && canImport(FirebaseCore)
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
#if canImport(FirebaseAppCheck)
import FirebaseAppCheck

/// App Check: 진짜 Virdie 앱(App Attest)에서 온 요청만 Firebase가 받도록
/// - TestFlight·App Store(Release 빌드): App Attest (안 되는 기기는 DeviceCheck)
/// - Xcode에서 실행(Debug 빌드, 시뮬레이터·실기기 모두): 디버그 토큰
///   → Xcode 콘솔에서 "🔑 [App Check]" 줄을 찾아 Firebase 콘솔 App Check → 디버그 토큰 관리에 등록
final class VirdieAppCheckFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        #if DEBUG
        let provider = AppCheckDebugProvider(app: app)
        print("🔑 [App Check] 디버그 토큰: \(provider?.localDebugToken() ?? "만들지 못함")")
        return provider
        #else
        if let attest = AppAttestProvider(app: app) { return attest }
        return DeviceCheckProvider(app: app)
        #endif
    }
}
#endif

@MainActor
final class FirebaseSync {
    static let shared = FirebaseSync()
    /// 패키지는 추가됐어도 GoogleService-Info.plist가 없으면 꺼 둠 (없이 configure하면 앱이 멈춤)
    static var isAvailable: Bool {
        Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
    }

    private var container: ModelContainer?
    /// FirebaseApp.app()로 확인하면 설정 전에 경고 로그가 찍혀서 직접 기록
    private static var configured = false
    private var listeners: [String: ListenerRegistration] = [:]
    /// 원격 값을 반영하는 동안에는 다시 올려 보내지 않음
    private var applyingRemote = false
    /// 이번 실행에서 종료 표시를 이미 보낸 게임 (종료 시각은 서버 규칙상 한 번만 적을 수 있음)
    private var markedFinished: Set<String> = []
    /// 마지막으로 서버와 맞춘 홀별 시각 — 바뀐 홀만 올리기 위함 ("플레이어ID#홀번호")
    private var syncedAt: [String: Double] = [:]

    private var db: Firestore { Firestore.firestore() }

    func start(container: ModelContainer) {
        guard Self.isAvailable else { return }
        if !Self.configured {
            #if canImport(FirebaseAppCheck)
            AppCheck.setAppCheckProviderFactory(VirdieAppCheckFactory())   // configure 전에 설정해야 함
            #else
            print("⚠️ [App Check] FirebaseAppCheck 패키지가 앱에 연결되지 않아 꺼져 있어요")
            #endif
            FirebaseApp.configure()
            CrashReport.configure()
            Self.configured = true
        }
        self.container = container
        Task {
            _ = try? await signIn()
            attachActiveGames()
        }
    }

    @discardableResult
    func signIn() async throws -> String {
        guard Self.isAvailable, Self.configured else { throw SharedGameError.unavailable }
        if let user = Auth.auth().currentUser { return user.uid }
        let result = try await Auth.auth().signInAnonymously()
        return result.user.uid
    }

    // MARK: 게임 만들기 (리더)

    func createGame(for round: Round) async throws -> String {
        let uid = try await signIn()
        let code = try await uniqueCode()
        let gameRef = db.collection("games").document()
        let holes = round.sortedHoles

        try await gameRef.setData([
            "code": code,
            "courseName": round.courseName,
            "pars": holes.map(\.par),
            "strokeIndexes": holes.map(\.strokeIndex),
            "leaderUID": uid,
            "memberUIDs": [uid],
            "status": "active",
            "createdAt": FieldValue.serverTimestamp(),
        ])

        // 초대코드 → 게임 ID (참가자는 이 문서 하나만 조회할 수 있음)
        try await db.collection("codes").document(code).setData([
            "gameId": gameRef.documentID, "leaderUID": uid,
            "createdAt": FieldValue.serverTimestamp(),
        ])

        round.remoteGameID = gameRef.documentID
        round.inviteCode = code
        round.isLeader = true
        round.myRemoteID = uid

        // 리더 본인 + 동반자 문서를 한 묶음으로 (게임 문서는 위에서 먼저 만들어 둬야 규칙이 리더를 확인할 수 있음)
        let players = gameRef.collection("players")
        let batch = db.batch()
        batch.setData([
            "name": round.myName, "order": 0, "ownerUID": uid, "isGuest": false,
            "holes": myHolesPayload(round, onlyChanged: false),
        ], forDocument: players.document(uid))
        for companion in round.sortedCompanions {
            let ref = players.document()
            companion.remoteID = ref.documentID
            companion.isRemoteUser = false
            batch.setData([
                "name": companion.name, "order": companion.order, "ownerUID": uid, "isGuest": true,
                "holes": companionPayload(companion, onlyChanged: false),
            ], forDocument: ref)
        }
        try await batch.commit()
        try container?.mainContext.save()
        listen(to: round)
        return code
    }

    // MARK: 게임 참가

    func joinGame(code rawCode: String, name: String) async throws -> Round {
        guard let context = container?.mainContext else { throw SharedGameError.unavailable }
        let uid = try await signIn()
        let code = rawCode.uppercased().filter { !$0.isWhitespace }

        // 1) 코드 → 게임 ID (목록 조회는 규칙상 금지, 코드를 정확히 알아야 함)
        guard code.count >= 6,
              let gameID = try await db.collection("codes").document(code).getDocument().data()?["gameId"] as? String
        else { throw SharedGameError.notFound }
        let gameRef = db.collection("games").document(gameID)

        // 이미 참가한 게임이면 기존 라운드를 그대로 이어서
        if let existing = try context.fetch(FetchDescriptor<Round>(predicate: #Predicate { $0.remoteGameID == gameID })).first {
            try RoundRepository.pauseActiveRounds(in: context, except: existing)
            existing.resume()
            try context.save()
            listen(to: existing)
            return existing
        }

        // 2) 멤버 등록 — 서버 규칙이 초대코드가 맞는지 확인 (이미 멤버면 실패해도 그대로 진행)
        do {
            try await gameRef.collection("members").document(uid).setData([
                "code": code, "joinedAt": FieldValue.serverTimestamp(),
            ])
        } catch {
            print("[같이 치기] 멤버 등록 건너뜀(이미 멤버일 수 있음): \(error.localizedDescription)")
        }

        // 3) 멤버가 된 뒤에야 게임 정보를 읽을 수 있음
        let gameSnapshot: DocumentSnapshot
        do { gameSnapshot = try await gameRef.getDocument() } catch { throw SharedGameError.notFound }
        guard let data = gameSnapshot.data(), (data["status"] as? String) == "active" else { throw SharedGameError.notFound }

        let pars = (data["pars"] as? [Int]) ?? CourseTemplate.defaultPars
        let strokeIndexes = (data["strokeIndexes"] as? [Int]) ?? CourseTemplate.defaultStrokeIndexes
        let playerCount = (try? await gameRef.collection("players").getDocuments().count) ?? 1

        try await gameRef.collection("players").document(uid).setData([
            "name": name, "order": playerCount, "ownerUID": uid, "isGuest": false,
        ], merge: true)

        try RoundRepository.pauseActiveRounds(in: context)
        let round = Round(courseName: (data["courseName"] as? String) ?? "같이 치기",
                          pars: pars, strokeIndexes: strokeIndexes)
        round.myName = name
        round.remoteGameID = gameID
        round.inviteCode = code
        round.isLeader = false
        round.myRemoteID = uid
        context.insert(round)
        try context.save()
        listen(to: round)
        return round
    }

    // MARK: 올리기 (내 입력 → 서버)

    /// RoundHooks.onChange에서 호출 — 바뀐 홀만 올림
    func push(_ round: Round) {
        guard Self.isAvailable, Self.configured, !applyingRemote, let gameID = round.remoteGameID, let myID = round.myRemoteID else { return }
        let players = db.collection("games").document(gameID).collection("players")
        // 한 번 저장할 때 바뀐 플레이어 문서들을 한 묶음(batch)으로 — 서버에 한 번에 반영되고, 일부만 올라가는 일이 없음
        let batch = db.batch()

        // 이름은 바뀔 수 있으니 매번 함께 (merge라 다른 값은 그대로)
        var mine: [String: Any] = ["name": round.myName]
        let myHoles = myHolesPayload(round, onlyChanged: true)
        if !myHoles.isEmpty { mine["holes"] = myHoles }
        batch.setData(mine, forDocument: players.document(myID), merge: true)
        // 동반자: 리더는 전체, 참가자는 (리더가 대신 기록하는 동반자를 고칠 수 없으므로) 올리지 않음
        if round.isLeader {
            // 자기 앱으로 기록하는 참가자의 타수는 절대 올리지 않음 (본인만 수정 가능)
            for companion in round.sortedCompanions where !companion.isRemoteUser {
                guard let remoteID = companion.remoteID else { continue }
                let payload = companionPayload(companion, onlyChanged: true)
                var data: [String: Any] = payload.isEmpty ? [:] : ["holes": payload]
                // 리더가 대신 기록하는 동반자만 이름을 바꿀 수 있음
                data["name"] = companion.name
                if !data.isEmpty {
                    batch.setData(data, forDocument: players.document(remoteID), merge: true)
                }
            }
            // 게임 중 새로 추가한 동반자
            for companion in round.sortedCompanions where companion.remoteID == nil {
                let ref = players.document()
                companion.remoteID = ref.documentID
                batch.setData([
                    "name": companion.name, "order": companion.order,
                    "ownerUID": myID, "isGuest": true,
                    "holes": companionPayload(companion, onlyChanged: false),
                ], forDocument: ref)
            }
        }
        batch.commit { error in
            if let error { CrashReport.record(error, where: "sync.push") }
        }
        // 종료 표시는 따로 보냄 — 앱을 다시 켠 뒤 같은 게임에 또 보내면 규칙상 거절되는데, 그게 기록 묶음까지 막지 않도록
        // 라운드 완료 → 게임 종료 표시
        if round.isLeader && round.isFinished && !markedFinished.contains(gameID) {
            markedFinished.insert(gameID)
            db.collection("games").document(gameID).updateData(["status": "finished", "finishedAt": FieldValue.serverTimestamp()])
            // 끝난 게임의 초대코드는 지워서 더 이상 참가할 수 없게 (코드 재사용 가능)
            if let code = round.inviteCode { db.collection("codes").document(code).delete() }
        }
    }

    private func myHolesPayload(_ round: Round, onlyChanged: Bool) -> [String: Any] {
        var result: [String: Any] = [:]
        let key = round.myRemoteID ?? "me"
        for hole in round.sortedHoles {
            let t = hole.updatedAt.timeIntervalSince1970
            let syncKey = "\(key)#\(hole.number)"
            guard t > 0, !onlyChanged || t > (syncedAt[syncKey] ?? 0) else { continue }
            result["\(hole.number)"] = ["s": hole.strokes, "p": hole.putts, "t": t]
            syncedAt[syncKey] = t
        }
        return result
    }

    private func companionPayload(_ companion: Companion, onlyChanged: Bool) -> [String: Any] {
        var result: [String: Any] = [:]
        let key = companion.remoteID ?? companion.id.uuidString
        for index in companion.strokes.indices {
            let t = companion.updatedAt(at: index)
            let syncKey = "\(key)#\(index + 1)"
            guard t > 0, !onlyChanged || t > (syncedAt[syncKey] ?? 0) else { continue }
            result["\(index + 1)"] = ["s": companion.strokes(at: index), "p": companion.putts(at: index), "t": t]
            syncedAt[syncKey] = t
        }
        return result
    }

    // MARK: 받기 (서버 → 내 화면)

    private func attachActiveGames() {
        guard let context = container?.mainContext,
              let rounds = try? context.fetch(FetchDescriptor<Round>(predicate: #Predicate { !$0.isFinished && $0.remoteGameID != nil }))
        else { return }
        rounds.forEach(listen(to:))
    }

    func listen(to round: Round) {
        guard Self.configured, let gameID = round.remoteGameID, listeners[gameID] == nil else { return }
        let roundID = round.id
        listeners[gameID] = db.collection("games").document(gameID).collection("players")
            .addSnapshotListener { [weak self] snapshot, _ in
                guard let snapshot else { return }
                let docs = snapshot.documents.map { ($0.documentID, $0.data()) }
                MainActor.assumeIsolated {
                    self?.apply(docs, toRoundID: roundID)
                }
            }
    }

    func stopListening(_ round: Round) {
        guard let gameID = round.remoteGameID else { return }
        listeners.removeValue(forKey: gameID)?.remove()
    }

    private func apply(_ docs: [(String, [String: Any])], toRoundID roundID: UUID) {
        guard let context = container?.mainContext,
              let round = try? RoundRepository.round(id: roundID, in: context) else { return }
        applyingRemote = true
        defer { applyingRemote = false }

        var changed = false
        for (docID, data) in docs {
            let holes = (data["holes"] as? [String: Any]) ?? [:]

            if docID == round.myRemoteID {
                // 내 타수는 내 기기가 기준 — 서버 값은 내 다른 기기(재설치 등)에서 올린 것일 때만 반영
                // (다른 사람은 규칙상 내 기록을 고칠 수 없음)
                for hole in round.sortedHoles {
                    guard let entry = holes["\(hole.number)"] as? [String: Any],
                          let t = entry["t"] as? Double,
                          t > hole.updatedAt.timeIntervalSince1970 else { continue }
                    // 서버 규칙은 모양만 검사하므로 값 범위는 여기서 앱 기준으로 맞춤 (타수 0~15, 퍼트 0~타수)
                    hole.strokes = min(max((entry["s"] as? Int) ?? hole.strokes, 0), Round.maxStrokesPerHole)
                    hole.putts = min(max((entry["p"] as? Int) ?? hole.putts, 0), hole.strokes)
                    hole.updatedAt = Date(timeIntervalSince1970: t)
                    syncedAt["\(docID)#\(hole.number)"] = t
                    changed = true
                }
                continue
            }

            let companion: Companion
            if let existing = round.sortedCompanions.first(where: { $0.remoteID == docID }) {
                companion = existing
            } else {
                companion = round.addCompanion(named: (data["name"] as? String) ?? "동반자")
                companion.remoteID = docID
                changed = true
            }
            companion.name = (data["name"] as? String) ?? companion.name
            companion.order = (data["order"] as? Int) ?? companion.order
            companion.isRemoteUser = !((data["isGuest"] as? Bool) ?? true)

            for (key, value) in holes {
                guard let number = Int(key), let entry = value as? [String: Any],
                      let t = entry["t"] as? Double, t > companion.updatedAt(at: number - 1) else { continue }
                // setStrokes/setPutts 가 타수 0~15, 퍼트 0~타수로 맞춤
                companion.setStrokes((entry["s"] as? Int) ?? 0, at: number - 1, updatedAt: t)
                companion.setPutts((entry["p"] as? Int) ?? 0, at: number - 1, updatedAt: t)
                syncedAt["\(docID)#\(number)"] = t
                changed = true
            }
        }

        if changed {
            try? context.save()
            // 내 기록이 바뀌었을 수 있으니 위젯·Live Activity·워치도 갱신 (서버로 다시 보내지는 않음)
            RoundHooks.onChange?(round)
        }
    }

    // MARK: 초대코드

    private func uniqueCode() async throws -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789") // 헷갈리는 0/O, 1/I 제외
        for _ in 0..<5 {
            let code = String((0..<6).map { _ in alphabet.randomElement()! })
            let existing = try await db.collection("codes").document(code).getDocument()
            if !existing.exists { return code }
        }
        return String((0..<6).map { _ in alphabet.randomElement()! })
    }
}

#else

/// Firebase 패키지를 추가하기 전 — 같이 치기 기능만 꺼진 상태로 앱은 정상 동작
@MainActor
final class FirebaseSync {
    static let shared = FirebaseSync()
    static let isAvailable = false

    func start(container: ModelContainer) {}
    func createGame(for round: Round) async throws -> String { throw SharedGameError.unavailable }
    func joinGame(code: String, name: String) async throws -> Round { throw SharedGameError.unavailable }
    func push(_ round: Round) {}
    func listen(to round: Round) {}
    func stopListening(_ round: Round) {}
}

#endif
