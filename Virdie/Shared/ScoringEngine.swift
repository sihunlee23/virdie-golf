//
//  ScoringEngine.swift
//  Virdie — Shared (iOS 앱, 위젯, watchOS 앱 공통)
//
//  UI·저장소와 무관한 순수 계산 로직입니다. Foundation만 사용하므로
//  단위 테스트하기 쉽고, 모든 타깃에서 그대로 공유할 수 있습니다.
//

import Foundation

// MARK: - 기본 타입

enum ScoringFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case stroke
    case stableford
    case modifiedStableford

    var id: String { rawValue }

    var label: String {
        switch self {
        case .stroke: return "스트로크"
        case .stableford: return "스테이블포드"
        case .modifiedStableford: return "변형 스테이블포드"
        }
    }
}

enum FairwayResult: String, Codable, CaseIterable, Sendable {
    case hit, left, right

    var label: String {
        switch self {
        case .hit: return "안착"
        case .left: return "좌측 미스"
        case .right: return "우측 미스"
        }
    }
}

/// 한 홀의 계산용 값. SwiftData 모델(HoleScore)에서 변환해 사용합니다.
struct HoleData: Codable, Equatable, Sendable {
    var par: Int
    var strokeIndex: Int          // 홀 핸디캡(난이도 순위) 1~18
    var strokes: Int              // 0 = 아직 입력하지 않음
    var putts: Int = 0
    var penalties: Int = 0
    var fairway: FairwayResult? = nil

    var isPlayed: Bool { strokes > 0 }
}

// MARK: - 계산 엔진

nonisolated enum ScoringEngine {

    // MARK: 용어

    /// 파 대비 결과 용어 (버디, 보기 등)
    static func termLabel(strokes: Int, par: Int) -> String {
        guard strokes > 0 else { return "-" }
        if strokes == 1 { return "홀인원" }
        let diff = strokes - par
        switch diff {
        case ...(-4): return "콘도르"
        case -3: return "알바트로스"
        case -2: return "이글"
        case -1: return "버디"
        case 0: return "파"
        case 1: return "보기"
        case 2: return "더블 보기"
        case 3: return "트리플 보기"
        default: return "+\(diff)"
        }
    }

    /// 파 대비 표기: E, -2, +5
    static func toParText(_ value: Int) -> String {
        value == 0 ? "E" : (value > 0 ? "+\(value)" : "\(value)")
    }

    // MARK: 핸디캡 배분

    /// 이 홀에서 받는(또는 플러스 핸디캡이면 돌려주는) 핸디캡 타수.
    /// 예) 코스 핸디캡 10 → Stroke Index 1~10 홀에서 1타씩.
    ///     코스 핸디캡 22 → 모든 홀 1타 + SI 1~4 홀 1타 추가.
    static func handicapStrokes(courseHandicap: Int, strokeIndex: Int, holeCount: Int = 18) -> Int {
        guard holeCount > 0 else { return 0 }
        if courseHandicap >= 0 {
            let base = courseHandicap / holeCount
            let extra = courseHandicap % holeCount
            return base + (strokeIndex <= extra ? 1 : 0)
        } else {
            // 플러스 핸디캡: 가장 쉬운 홀부터 타수를 돌려줌
            let plus = -courseHandicap
            let base = plus / holeCount
            let extra = plus % holeCount
            return -(base + (strokeIndex > holeCount - extra ? 1 : 0))
        }
    }

    static func netStrokes(_ hole: HoleData, courseHandicap: Int, holeCount: Int = 18) -> Int? {
        guard hole.isPlayed else { return nil }
        return hole.strokes - handicapStrokes(courseHandicap: courseHandicap,
                                              strokeIndex: hole.strokeIndex,
                                              holeCount: holeCount)
    }

    // MARK: 스테이블포드

    /// 표준 스테이블포드: 네트 기준 더블 보기 이상 0점, 보기 1점, 파 2점, 버디 3점 ...
    static func stablefordPoints(_ hole: HoleData, courseHandicap: Int, holeCount: Int = 18) -> Int? {
        guard let net = netStrokes(hole, courseHandicap: courseHandicap, holeCount: holeCount) else { return nil }
        return max(0, 2 - (net - hole.par))
    }

    /// 변형 스테이블포드: 알바트로스 이상 8, 이글 5, 버디 2, 파 0, 보기 -1, 더블 보기 이상 -3
    static func modifiedStablefordPoints(_ hole: HoleData, courseHandicap: Int, holeCount: Int = 18) -> Int? {
        guard let net = netStrokes(hole, courseHandicap: courseHandicap, holeCount: holeCount) else { return nil }
        switch net - hole.par {
        case ...(-3): return 8
        case -2: return 5
        case -1: return 2
        case 0: return 0
        case 1: return -1
        default: return -3
        }
    }

    /// 형식에 맞는 라운드 합계 (스트로크면 총타수, 스테이블포드면 포인트 합)
    static func total(_ holes: [HoleData], format: ScoringFormat, courseHandicap: Int) -> Int {
        let count = holes.count
        switch format {
        case .stroke:
            return holes.reduce(0) { $0 + $1.strokes }
        case .stableford:
            return holes.compactMap { stablefordPoints($0, courseHandicap: courseHandicap, holeCount: count) }.reduce(0, +)
        case .modifiedStableford:
            return holes.compactMap { modifiedStablefordPoints($0, courseHandicap: courseHandicap, holeCount: count) }.reduce(0, +)
        }
    }

    // MARK: WHS (월드핸디캡시스템) — 참고용 비공식 계산

    /// 코스 핸디캡 = 핸디캡 인덱스 × (슬로프 / 113) + (코스 레이팅 − 파)
    static func courseHandicap(handicapIndex: Double, slopeRating: Int, courseRating: Double, par: Int) -> Int {
        Int((handicapIndex * Double(slopeRating) / 113.0 + (courseRating - Double(par))).rounded())
    }

    /// 핸디캡 산정용 최대 홀 스코어 = 네트 더블 보기 (파 + 2 + 받는 핸디캡 타수)
    static func netDoubleBogey(_ hole: HoleData, courseHandicap: Int, holeCount: Int = 18) -> Int {
        hole.par + 2 + handicapStrokes(courseHandicap: courseHandicap, strokeIndex: hole.strokeIndex, holeCount: holeCount)
    }

    /// 조정 총타수: 홀별로 네트 더블 보기 상한 적용, 치지 않은 홀은 네트 파로 기록
    static func adjustedGrossScore(_ holes: [HoleData], courseHandicap: Int) -> Int {
        let count = holes.count
        return holes.reduce(0) { sum, hole in
            let received = handicapStrokes(courseHandicap: courseHandicap, strokeIndex: hole.strokeIndex, holeCount: count)
            guard hole.isPlayed else { return sum + hole.par + received }
            return sum + min(hole.strokes, hole.par + 2 + received)
        }
    }

    /// 스코어 디퍼렌셜 = (113 / 슬로프) × (조정 총타수 − 코스 레이팅 − PCC), 소수 첫째 자리 반올림
    static func scoreDifferential(adjustedGrossScore: Int, courseRating: Double, slopeRating: Int, pcc: Double = 0) -> Double {
        guard slopeRating > 0 else { return 0 }
        let raw = (113.0 / Double(slopeRating)) * (Double(adjustedGrossScore) - courseRating - pcc)
        return (raw * 10).rounded() / 10
    }

    /// 핸디캡 인덱스: 최근 20개 디퍼렌셜 중 좋은 8개 평균 (20개 미만이면 WHS 표에 따라 조정).
    /// `differentials`는 오래된 것 → 최근 순서로 전달합니다.
    /// 소프트캡/하드캡, 예외적 스코어 감산은 구현하지 않았으므로 공식 인덱스가 아닌 '추정치'로 표시하세요.
    static func estimatedHandicapIndex(differentials: [Double]) -> Double? {
        let recent = Array(differentials.suffix(20))
        let n = recent.count
        guard n >= 3 else { return nil }

        let useCount: Int
        let adjustment: Double
        switch n {
        case 3: (useCount, adjustment) = (1, -2.0)
        case 4: (useCount, adjustment) = (1, -1.0)
        case 5: (useCount, adjustment) = (1, 0)
        case 6: (useCount, adjustment) = (2, -1.0)
        case 7...8: (useCount, adjustment) = (2, 0)
        case 9...11: (useCount, adjustment) = (3, 0)
        case 12...14: (useCount, adjustment) = (4, 0)
        case 15...16: (useCount, adjustment) = (5, 0)
        case 17...18: (useCount, adjustment) = (6, 0)
        case 19: (useCount, adjustment) = (7, 0)
        default: (useCount, adjustment) = (8, 0)
        }

        let best = recent.sorted().prefix(useCount)
        let average = best.reduce(0, +) / Double(useCount) + adjustment
        return min(54.0, (average * 10).rounded() / 10)
    }

    // MARK: 경기 분석

    /// 그린 적중(GIR): 퍼팅 전 타수가 파 − 2 이하. 퍼팅 수를 입력하지 않았으면 nil.
    static func isGreenInRegulation(_ hole: HoleData) -> Bool? {
        guard hole.isPlayed, hole.putts > 0 else { return nil }
        return hole.strokes - hole.putts <= hole.par - 2
    }

    static func stats(for holes: [HoleData]) -> RoundStats {
        let played = holes.filter(\.isPlayed)
        var stats = RoundStats()
        stats.holesPlayed = played.count
        stats.totalStrokes = played.reduce(0) { $0 + $1.strokes }
        stats.toPar = played.reduce(0) { $0 + ($1.strokes - $1.par) }
        stats.totalPutts = played.reduce(0) { $0 + $1.putts }
        stats.penalties = played.reduce(0) { $0 + $1.penalties }

        // 페어웨이: 파 3 제외, 결과를 입력한 홀만 집계
        let fairwayHoles = played.filter { $0.par > 3 && $0.fairway != nil }
        stats.fairwayAttempts = fairwayHoles.count
        stats.fairwaysHit = fairwayHoles.filter { $0.fairway == .hit }.count

        let girResults = played.compactMap { isGreenInRegulation($0) }
        stats.girAttempts = girResults.count
        stats.greensInRegulation = girResults.filter { $0 }.count

        for hole in played {
            let bucket: ScoreBucket
            switch hole.strokes - hole.par {
            case ...(-2): bucket = .eagleOrBetter
            case -1: bucket = .birdie
            case 0: bucket = .par
            case 1: bucket = .bogey
            default: bucket = .doubleOrWorse
            }
            stats.distribution[bucket, default: 0] += 1
        }

        for par in [3, 4, 5] {
            let group = played.filter { $0.par == par }
            if !group.isEmpty {
                stats.averageByPar[par] = Double(group.reduce(0) { $0 + $1.strokes }) / Double(group.count)
            }
        }
        return stats
    }
}

enum ScoreBucket: String, CaseIterable, Codable, Sendable {
    case eagleOrBetter, birdie, par, bogey, doubleOrWorse

    var label: String {
        switch self {
        case .eagleOrBetter: return "이글 이하"
        case .birdie: return "버디"
        case .par: return "파"
        case .bogey: return "보기"
        case .doubleOrWorse: return "더블 이상"
        }
    }
}

struct RoundStats: Equatable, Sendable {
    var holesPlayed = 0
    var totalStrokes = 0
    var toPar = 0
    var totalPutts = 0
    var penalties = 0
    var fairwaysHit = 0
    var fairwayAttempts = 0
    var greensInRegulation = 0
    var girAttempts = 0
    var distribution: [ScoreBucket: Int] = [:]
    var averageByPar: [Int: Double] = [:]

    var fairwayPercent: Double? { fairwayAttempts > 0 ? Double(fairwaysHit) / Double(fairwayAttempts) : nil }
    var girPercent: Double? { girAttempts > 0 ? Double(greensInRegulation) / Double(girAttempts) : nil }
    var puttsPerHole: Double? { holesPlayed > 0 ? Double(totalPutts) / Double(holesPlayed) : nil }
}
