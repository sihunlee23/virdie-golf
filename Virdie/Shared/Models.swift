//
//  Models.swift
//  Virdie — Shared (iOS 앱, 위젯, watchOS 앱 공통)
//
//  SwiftData 모델. CloudKit 동기화를 나중에 켤 수 있도록
//  모든 속성에 기본값을 주고, 관계는 옵셔널로 두었습니다.
//

import Foundation
import SwiftData

@Model
final class Round {
    var id: UUID = UUID()
    var date: Date = Date()
    var courseName: String = ""
    var courseRating: Double?
    var slopeRating: Int?
    var courseHandicap: Int = 0
    var formatRaw: String = ScoringFormat.stroke.rawValue
    var currentHoleIndex: Int = 0
    var isFinished: Bool = false
    /// 중간 저장(일시 정지)된 라운드 — 나중에 "이어하기"로 다시 진행
    var isPaused: Bool = false
    /// 라운드 단위 변경 시각 (현재 홀, 종료 여부) — 워치 동기화 병합에 사용
    var updatedAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \HoleScore.round)
    var holes: [HoleScore]? = []

    /// 동반자 (내 기록은 holes, 동반자 기록은 Companion에 저장)
    @Relationship(deleteRule: .cascade, inverse: \Companion.round)
    var companions: [Companion]? = []

    // MARK: 같이 치기 (Firebase)
    /// 내 이름 (동반자 화면과 같이 치기 게임에 표시)
    var myName: String = "나"
    /// Firebase 게임 문서 ID — 값이 있으면 같이 치기 라운드
    var remoteGameID: String?
    /// 초대코드 (6자리)
    var inviteCode: String?
    /// 내가 게임을 만든 리더인지 (리더는 모든 사람의 타수 입력 가능)
    var isLeader: Bool = true
    /// Firebase에서의 내 플레이어 ID
    var myRemoteID: String?
    /// 웹 스코어카드 공유 링크 ID (shares/{ID}) — 값이 있으면 타수가 바뀔 때마다 웹에도 반영
    /// 새로 추가한 옵셔널 속성이라 자동(가벼운) 이전으로 충분 (SchemaVersions.swift 규칙 1)
    var webShareID: String?

    init(id: UUID = UUID(),
         courseName: String,
         pars: [Int],
         strokeIndexes: [Int],
         distances: [Int?] = [],
         courseHandicap: Int = 0,
         courseRating: Double? = nil,
         slopeRating: Int? = nil,
         format: ScoringFormat = .stroke) {
        self.id = id
        self.courseName = courseName
        self.courseHandicap = courseHandicap
        self.courseRating = courseRating
        self.slopeRating = slopeRating
        self.formatRaw = format.rawValue
        self.holes = zip(pars.indices, zip(pars, strokeIndexes)).map { index, pair in
            let hole = HoleScore(number: index + 1, par: pair.0, strokeIndex: pair.1)
            hole.distance = distances.indices.contains(index) ? distances[index] : nil
            return hole
        }
    }

    var format: ScoringFormat {
        get { ScoringFormat(rawValue: formatRaw) ?? .stroke }
        set { formatRaw = newValue.rawValue }
    }

    /// SwiftData 관계 배열은 순서가 보장되지 않으므로 항상 이 값을 사용합니다.
    var sortedHoles: [HoleScore] {
        (holes ?? []).sorted { $0.number < $1.number }
    }

    var currentHole: HoleScore? {
        let list = sortedHoles
        return list.indices.contains(currentHoleIndex) ? list[currentHoleIndex] : nil
    }

    var holeData: [HoleData] { sortedHoles.map(\.data) }

    var totalStrokes: Int { sortedHoles.reduce(0) { $0 + $1.strokes } }

    /// 입력한 홀 기준 파 대비 (진행 중에도 의미 있는 값)
    var toPar: Int {
        sortedHoles.filter { $0.strokes > 0 }.reduce(0) { $0 + ($1.strokes - $1.par) }
    }

    var formatTotal: Int {
        ScoringEngine.total(holeData, format: format, courseHandicap: courseHandicap)
    }

    var stats: RoundStats { ScoringEngine.stats(for: holeData) }

    /// 코스 레이팅·슬로프가 있고 18홀을 모두 친 경우에만 디퍼렌셜 계산
    var scoreDifferential: Double? {
        guard let courseRating, let slopeRating, sortedHoles.count == 18,
              sortedHoles.allSatisfy({ $0.strokes > 0 }) else { return nil }
        let ags = ScoringEngine.adjustedGrossScore(holeData, courseHandicap: courseHandicap)
        return ScoringEngine.scoreDifferential(adjustedGrossScore: ags, courseRating: courseRating, slopeRating: slopeRating)
    }

    // MARK: 터치 입력 (위젯·워치·앱 공통)

    static let maxStrokesPerHole = 15

    /// 현재 홀 타수 증감. 한 번 탭 = 1타.
    func adjustCurrentHole(by delta: Int) {
        guard let hole = currentHole else { return }
        hole.strokes = min(max(hole.strokes + delta, 0), Self.maxStrokesPerHole)
        // 퍼팅 수가 타수보다 많아지지 않게 보정
        hole.putts = min(hole.putts, hole.strokes)
        hole.penalties = min(hole.penalties, max(hole.strokes - hole.putts, 0))
        hole.trimShots()
        hole.updatedAt = .now
    }

    /// 퍼트 기록: +1이면 퍼트와 타수를 함께 1 올리고, -1이면 함께 1 내린다.
    func recordPutt(_ delta: Int) {
        guard let hole = currentHole else { return }
        if delta > 0 {
            guard hole.strokes < Self.maxStrokesPerHole else { return }
            hole.strokes += 1
            hole.putts += 1
        } else if delta < 0 {
            guard hole.putts > 0 else { return }
            hole.putts -= 1
            hole.strokes = max(hole.strokes - 1, 0)
            hole.trimShots()
        }
        hole.updatedAt = .now
    }

    /// 벌타 기록: +1이면 벌타와 타수를 함께 1 올리고, -1이면 함께 1 내린다.
    func recordPenalty(_ delta: Int) {
        guard let hole = currentHole else { return }
        if delta > 0 {
            guard hole.strokes < Self.maxStrokesPerHole else { return }
            hole.strokes += 1
            hole.penalties += 1
        } else if delta < 0 {
            guard hole.penalties > 0 else { return }
            hole.penalties -= 1
            hole.strokes = max(hole.strokes - 1, 0)
            hole.trimShots()
        }
        hole.updatedAt = .now
    }

    func adjustCurrentPutts(by delta: Int) {
        guard let hole = currentHole else { return }
        hole.putts = min(max(hole.putts + delta, 0), hole.strokes)
        hole.updatedAt = .now
    }

    func moveHole(by delta: Int) {
        let count = sortedHoles.count
        guard count > 0 else { return }
        currentHoleIndex = min(max(currentHoleIndex + delta, 0), count - 1)
        updatedAt = .now
    }

    func finish() {
        isFinished = true
        isPaused = false
        updatedAt = .now
    }

    /// 중간 저장: 기록은 그대로 두고 진행 중 상태만 멈춤
    func pause() {
        isPaused = true
        updatedAt = .now
    }

    /// 이어하기 (완료한 라운드를 다시 여는 경우 포함)
    func resume() {
        isFinished = false
        isPaused = false
        updatedAt = .now
    }

    /// 진행 중(완료도, 중간 저장도 아님)
    var isActive: Bool { !isFinished && !isPaused }

    /// 입력한 홀 수
    var playedHoleCount: Int { sortedHoles.filter { $0.strokes > 0 }.count }

    // MARK: 코스 정보 편집

    /// 홀 핸디캡(Stroke Index) 변경. 같은 번호를 쓰던 다른 홀과 서로 맞바꿔 중복을 막습니다.
    func setStrokeIndex(_ newValue: Int, for hole: HoleScore) {
        let oldValue = hole.strokeIndex
        guard newValue != oldValue else { return }
        if let other = sortedHoles.first(where: { $0 !== hole && $0.strokeIndex == newValue }) {
            other.strokeIndex = oldValue
            other.updatedAt = .now
        }
        hole.strokeIndex = newValue
        hole.updatedAt = .now
    }

    func setPar(_ newValue: Int, for hole: HoleScore) {
        hole.par = min(max(newValue, 3), 6)
        hole.updatedAt = .now
    }

    /// 핸디캡 번호가 1~N으로 겹치지 않게 들어가 있는지
    var hasValidStrokeIndexes: Bool {
        Set(sortedHoles.map(\.strokeIndex)) == Set(1...max(sortedHoles.count, 1))
    }

    var totalPar: Int { sortedHoles.reduce(0) { $0 + $1.par } }

    // MARK: 동반자

    var sortedCompanions: [Companion] {
        (companions ?? []).sorted { $0.order < $1.order }
    }

    var pars: [Int] { sortedHoles.map(\.par) }

    var isSharedGame: Bool { remoteGameID != nil }

    /// 이 동반자의 타수를 내가 고칠 수 있는지
    /// - 혼자 기록: 모두 가능
    /// - 같이 기록: 자기 Virdie 앱으로 직접 기록하는 사람은 아무도 못 고침(리더 포함, 공정성)
    ///   앱이 없어 리더가 대신 기록해 주는 동반자만 리더가 고칠 수 있음
    func canEdit(_ companion: Companion) -> Bool {
        guard isSharedGame else { return true }
        return isLeader && !companion.isRemoteUser
    }

    @discardableResult
    func addCompanion(named name: String) -> Companion {
        let companion = Companion(name: name, order: (sortedCompanions.last?.order ?? 0) + 1,
                                  holeCount: sortedHoles.count)
        if companions == nil { companions = [] }
        companions?.append(companion)
        return companion
    }
}

/// 동반자 한 명의 홀별 기록
@Model
final class Companion {
    var id: UUID = UUID()
    var name: String = ""
    var order: Int = 0
    /// 같이 치기: Firebase 플레이어 문서 ID
    var remoteID: String?
    /// 같이 치기: 본인 기기에서 직접 입력하는 참가자 (false면 리더가 대신 기록하는 동반자)
    var isRemoteUser: Bool = false
    var strokes: [Int] = []
    var putts: [Int] = []
    /// 홀별 마지막 수정 시각 (초) — 동기화 때 나중 값이 이김
    var holeUpdatedAt: [Double] = []
    var round: Round?

    init(name: String, order: Int, holeCount: Int) {
        self.name = name
        self.order = order
        self.strokes = Array(repeating: 0, count: holeCount)
        self.putts = Array(repeating: 0, count: holeCount)
        self.holeUpdatedAt = Array(repeating: 0, count: holeCount)
    }

    private func ensureCount(_ count: Int) {
        if strokes.count < count { strokes += Array(repeating: 0, count: count - strokes.count) }
        if putts.count < count { putts += Array(repeating: 0, count: count - putts.count) }
        if holeUpdatedAt.count < count { holeUpdatedAt += Array(repeating: 0, count: count - holeUpdatedAt.count) }
    }

    func strokes(at index: Int) -> Int { strokes.indices.contains(index) ? strokes[index] : 0 }
    func putts(at index: Int) -> Int { putts.indices.contains(index) ? putts[index] : 0 }
    func updatedAt(at index: Int) -> Double { holeUpdatedAt.indices.contains(index) ? holeUpdatedAt[index] : 0 }

    func setStrokes(_ value: Int, at index: Int, updatedAt time: Double = Date().timeIntervalSince1970) {
        guard index >= 0 else { return }
        ensureCount(index + 1)
        strokes[index] = min(max(value, 0), Round.maxStrokesPerHole)
        putts[index] = min(putts[index], strokes[index])
        holeUpdatedAt[index] = time
    }

    func setPutts(_ value: Int, at index: Int, updatedAt time: Double = Date().timeIntervalSince1970) {
        guard index >= 0 else { return }
        ensureCount(index + 1)
        putts[index] = min(max(value, 0), strokes[index])
        holeUpdatedAt[index] = time
    }

    var totalStrokes: Int { strokes.reduce(0, +) }
    var playedHoleCount: Int { strokes.filter { $0 > 0 }.count }

    /// 입력한 홀 기준 파 대비
    func toPar(pars: [Int]) -> Int {
        zip(strokes, pars).reduce(0) { $0 + ($1.0 > 0 ? $1.0 - $1.1 : 0) }
    }
}

@Model
final class HoleScore {
    var number: Int = 1
    var par: Int = 4
    var strokeIndex: Int = 1
    /// 홀 거리(m). 코스 정보가 없으면 nil
    var distance: Int?
    var strokes: Int = 0
    var putts: Int = 0
    var penalties: Int = 0
    var fairwayRaw: String?
    /// 홀 단위 변경 시각 — 워치/아이폰 중 나중에 입력한 값이 이김
    var updatedAt: Date = Date.distantPast
    var round: Round?

    // MARK: 위치 (GPS)
    /// 샷 위치 기록 — +를 누른 순간의 위치들 (JSON으로 저장)
    var shotsData: Data?
    /// 이 홀의 그린 위치(이전 라운드에서 학습한 값). 없으면 거리 표시는 "–"
    var greenLat: Double?
    var greenLon: Double?
    /// 이번 라운드에서 첫 퍼트를 누른 위치 = 그린 위 한 지점 (다음 라운드의 학습 재료)
    var puttLat: Double?
    var puttLon: Double?
    /// 같은 골프장·같은 9홀 코스·같은 홀을 찾기 위한 키 (예: "ray-castle/캐슬/3")
    var courseKey: String?

    init(number: Int, par: Int, strokeIndex: Int) {
        self.number = number
        self.par = par
        self.strokeIndex = strokeIndex
    }

    var fairway: FairwayResult? {
        get { fairwayRaw.flatMap(FairwayResult.init(rawValue:)) }
        set { fairwayRaw = newValue?.rawValue; updatedAt = .now }
    }

    var data: HoleData {
        HoleData(par: par, strokeIndex: strokeIndex, strokes: strokes,
                 putts: putts, penalties: penalties, fairway: fairway)
    }

    var termLabel: String { ScoringEngine.termLabel(strokes: strokes, par: par) }

    // MARK: 샷 위치

    var shots: [GeoPoint] {
        get { shotsData.flatMap { try? JSONDecoder().decode([GeoPoint].self, from: $0) } ?? [] }
        set { shotsData = newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue) }
    }

    /// 실제로 휘두른 샷 수 (벌타는 위치가 없음)
    var swingCount: Int { max(strokes - penalties, 0) }

    var greenPoint: GeoPoint? {
        guard let greenLat, let greenLon else { return nil }
        return GeoPoint(lat: greenLat, lon: greenLon)
    }

    /// +를 누른 순간의 위치 기록. 첫 퍼트라면 그린 학습용으로도 저장
    func addShot(_ point: GeoPoint, isPutt: Bool) {
        var list = shots
        guard list.count < swingCount else { return }
        list.append(point)
        shots = list
        if isPutt, puttLat == nil {
            puttLat = point.lat
            puttLon = point.lon
        }
        updatedAt = .now
    }

    /// 타수를 줄였을 때 남는 위치 기록 정리
    func trimShots() {
        var list = shots
        guard list.count > swingCount else { return }
        list.removeLast(list.count - swingCount)
        shots = list
        if putts == 0 { puttLat = nil; puttLon = nil }
    }

    /// 직전 샷 거리(m): 마지막 두 위치 사이
    var lastShotDistance: Int? {
        let list = shots
        guard list.count >= 2 else { return nil }
        return Int(list[list.count - 2].distance(to: list[list.count - 1]).rounded())
    }
}

/// 위도·경도 한 점 (CoreLocation 없이 위젯에서도 쓸 수 있게 단순한 구조)
nonisolated struct GeoPoint: Codable, Hashable, Sendable {
    var lat: Double
    var lon: Double
    var time: Date?

    /// 두 점 사이 거리(m) — 하버사인 공식
    func distance(to other: GeoPoint) -> Double {
        let r = 6_371_000.0
        let dLat = (other.lat - lat) * .pi / 180
        let dLon = (other.lon - lon) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat * .pi / 180) * cos(other.lat * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return r * 2 * atan2(sqrt(a), sqrt(1 - a))
    }
}

// MARK: - 기본 코스 템플릿

enum CourseTemplate {
    /// 파 72 기본 템플릿 (실제 코스 데이터가 없을 때 빠른 시작용)
    static let defaultPars = [4, 4, 3, 5, 4, 4, 3, 4, 5,
                              4, 3, 4, 5, 4, 4, 3, 5, 4]
    static let defaultStrokeIndexes = [7, 3, 17, 1, 11, 5, 15, 9, 13,
                                       8, 16, 4, 2, 12, 6, 18, 10, 14]

    static let defaultDistances: [Int?] = [352, 338, 158, 472, 365, 341, 165, 329, 488,
                                           347, 172, 358, 495, 336, 371, 149, 476, 344]

    static func quickRound(name: String = "빠른 라운드", courseHandicap: Int = 0,
                           format: ScoringFormat = .stroke, pars: [Int]? = nil,
                           strokeIndexes: [Int]? = nil, distances: [Int?]? = nil) -> Round {
        let usePars = (pars?.count == defaultPars.count) ? pars! : defaultPars
        // 골프장 DB에서 온 핸디캡은 1~18이 한 번씩 있어야 사용
        let useIndexes = strokeIndexes.flatMap { Set($0) == Set(1...18) && $0.count == 18 ? $0 : nil }
            ?? defaultStrokeIndexes
        // 파를 직접 입력했다면 예시 거리는 맞지 않으므로 비워 둠
        let useDistances: [Int?] = distances ?? (usePars == defaultPars ? defaultDistances : [])
        return Round(courseName: name, pars: usePars, strokeIndexes: useIndexes,
                     distances: useDistances, courseHandicap: courseHandicap, format: format)
    }
}
