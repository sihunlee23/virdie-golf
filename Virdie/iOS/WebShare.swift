//
//  WebShare.swift
//  Virdie iOS 앱 타깃 — 웹 스코어카드 공유 링크 (앱이 없는 사람도 브라우저로 실시간 스코어 보기)
//
//  Firestore 구조 (보안 규칙: Firebase/firestore.rules)
//    shares/{공유ID}        공개 — 링크를 아는 누구나 읽기. 골프장·날짜·파·이름·타수·퍼트만 (uid 없음)
//    shareOwners/{공유ID}   비공개 — 만든 사람 uid. 수정·삭제 권한 확인용
//  - 만들기·끊기는 두 문서를 한 번에(batch) 써야 규칙을 통과
//  - 링크: AppLinks.shareWeb + "?s=공유ID"
//  - 라운드가 바뀔 때마다(RoundHooks) 공개 문서를 통째로 덮어씀 → 웹 페이지가 실시간으로 바뀜
//

import Foundation
import SwiftData

enum WebShareError: LocalizedError {
    case unavailable
    var errorDescription: String? { "웹 공유가 아직 준비되지 않았어요. 인터넷 연결을 확인해 주세요." }
}

#if canImport(FirebaseFirestore) && canImport(FirebaseAuth) && canImport(FirebaseCore)
import FirebaseFirestore

@MainActor
final class WebShare {
    static let shared = WebShare()

    /// 웹 페이지 주소가 정해져 있고 Firebase가 켜져 있을 때만 기능을 보여 줌
    static var isAvailable: Bool { AppLinks.shareWeb != nil && FirebaseSync.isAvailable }

    private var db: Firestore { Firestore.firestore() }

    /// 이 라운드의 공유 링크 (아직 안 만들었으면 nil)
    func link(for round: Round) -> URL? {
        guard let id = round.webShareID, let base = AppLinks.shareWeb,
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = [URLQueryItem(name: "s", value: id)]
        return components.url
    }

    /// 공유 링크 만들기 (이미 있으면 그대로 돌려줌)
    func start(_ round: Round, context: ModelContext) async throws -> URL {
        guard Self.isAvailable else { throw WebShareError.unavailable }
        if let url = link(for: round) { return url }
        let uid = try await FirebaseSync.shared.signIn()
        let id = db.collection("shares").document().documentID   // 자동 ID 20자 (규칙: 20자 이상)

        let batch = db.batch()
        batch.setData(["ownerUID": uid, "createdAt": FieldValue.serverTimestamp()],
                      forDocument: db.collection("shareOwners").document(id))
        batch.setData(payload(round), forDocument: db.collection("shares").document(id))
        try await batch.commit()

        round.webShareID = id
        try? context.save()
        guard let url = link(for: round) else { throw WebShareError.unavailable }
        return url
    }

    /// 타수가 바뀔 때마다 공개 문서 갱신 (통신이 끊겨도 Firestore가 모아 뒀다가 보냄)
    func push(_ round: Round) {
        guard Self.isAvailable, let id = round.webShareID else { return }
        db.collection("shares").document(id).setData(payload(round)) { error in
            if let error { print("⚠️ [웹 공유] 갱신 실패: \(error.localizedDescription)") }
        }
    }

    /// 공유 끊기: 공개 문서와 소유자 문서를 함께 삭제 → 링크를 열면 "찾을 수 없어요"
    func stop(_ round: Round, context: ModelContext) async throws {
        guard let id = round.webShareID else { return }
        let batch = db.batch()
        batch.deleteDocument(db.collection("shares").document(id))
        batch.deleteDocument(db.collection("shareOwners").document(id))
        try await batch.commit()
        round.webShareID = nil
        try? context.save()
    }

    /// 공개 문서 내용 — 규칙(validShare)과 같은 제한: 골프장 60자, 이름 30자, 최대 8명, 36홀
    private func payload(_ round: Round) -> [String: Any] {
        let holes = Array(round.sortedHoles.prefix(36))
        let holeCount = holes.count
        func pad(_ values: [Int]) -> [Int] {
            Array((values + Array(repeating: 0, count: holeCount)).prefix(holeCount))
        }
        var players: [[String: Any]] = [[
            "name": String(round.myName.prefix(30)),
            "strokes": holes.map(\.strokes),
            "putts": holes.map(\.putts),
        ]]
        for companion in round.sortedCompanions.prefix(7) {
            players.append([
                "name": String(companion.name.prefix(30)),
                "strokes": pad(companion.strokes),
                "putts": pad(companion.putts),
            ])
        }
        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian)
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        return [
            "courseName": String(round.courseName.prefix(60)),
            "playedAt": day.string(from: round.date),
            "pars": holes.map(\.par),
            "players": players,
            "status": round.isFinished ? "final" : "live",
            "updatedAt": FieldValue.serverTimestamp(),
        ]
    }
}

#else

/// Firebase 패키지가 없을 때 — 웹 공유만 꺼진 상태로 앱은 정상 동작
@MainActor
final class WebShare {
    static let shared = WebShare()
    static let isAvailable = false
    func link(for round: Round) -> URL? { nil }
    func start(_ round: Round, context: ModelContext) async throws -> URL { throw WebShareError.unavailable }
    func push(_ round: Round) {}
    func stop(_ round: Round, context: ModelContext) async throws {}
}

#endif
