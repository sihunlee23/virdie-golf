//
//  ScoringEngineTests.swift
//  점수 계산 · 핸디캡 · 통계 (ScoringEngine) 검사
//  기대값은 WHS·스테이블포드 공식으로 따로 계산해 확인한 값
//

import XCTest
@testable import VirdieCore

final class ScoringEngineTests: XCTestCase {

    private func hole(_ par: Int, si: Int = 1, strokes: Int, putts: Int = 0) -> HoleData {
        HoleData(par: par, strokeIndex: si, strokes: strokes, putts: putts)
    }

    // MARK: 용어

    func testTermLabels() {
        XCTAssertEqual(ScoringEngine.termLabel(strokes: 3, par: 4), "버디")
        XCTAssertEqual(ScoringEngine.termLabel(strokes: 4, par: 4), "파")
        XCTAssertEqual(ScoringEngine.termLabel(strokes: 5, par: 4), "보기")
        XCTAssertEqual(ScoringEngine.termLabel(strokes: 6, par: 4), "더블 보기")
        XCTAssertEqual(ScoringEngine.termLabel(strokes: 3, par: 5), "이글")
        XCTAssertEqual(ScoringEngine.termLabel(strokes: 2, par: 5), "알바트로스")
        XCTAssertEqual(ScoringEngine.termLabel(strokes: 1, par: 3), "홀인원", "홀인원은 이글보다 우선")
        XCTAssertEqual(ScoringEngine.termLabel(strokes: 9, par: 4), "+5")
        XCTAssertEqual(ScoringEngine.termLabel(strokes: 0, par: 4), "-", "입력 안 한 홀")
    }

    func testToParText() {
        XCTAssertEqual(ScoringEngine.toParText(0), "E")
        XCTAssertEqual(ScoringEngine.toParText(3), "+3")
        XCTAssertEqual(ScoringEngine.toParText(-2), "-2")
    }

    // MARK: 핸디캡 배분

    func testHandicapStrokes() {
        // 코스 핸디캡 10 → 핸디캡 1~10번 홀에서 1타
        XCTAssertEqual(ScoringEngine.handicapStrokes(courseHandicap: 10, strokeIndex: 10), 1)
        XCTAssertEqual(ScoringEngine.handicapStrokes(courseHandicap: 10, strokeIndex: 11), 0)
        // 22 → 모든 홀 1타 + 1~4번 홀 1타 더
        XCTAssertEqual(ScoringEngine.handicapStrokes(courseHandicap: 22, strokeIndex: 4), 2)
        XCTAssertEqual(ScoringEngine.handicapStrokes(courseHandicap: 22, strokeIndex: 5), 1)
        XCTAssertEqual(ScoringEngine.handicapStrokes(courseHandicap: 18, strokeIndex: 18), 1)
        XCTAssertEqual(ScoringEngine.handicapStrokes(courseHandicap: 0, strokeIndex: 1), 0)
        // 플러스 핸디캡 2 → 가장 쉬운 두 홀(17, 18번)에서 1타 돌려줌
        XCTAssertEqual(ScoringEngine.handicapStrokes(courseHandicap: -2, strokeIndex: 18), -1)
        XCTAssertEqual(ScoringEngine.handicapStrokes(courseHandicap: -2, strokeIndex: 17), -1)
        XCTAssertEqual(ScoringEngine.handicapStrokes(courseHandicap: -2, strokeIndex: 16), 0)
    }

    // MARK: 스테이블포드

    func testStablefordPoints() {
        XCTAssertEqual(ScoringEngine.stablefordPoints(hole(4, strokes: 5), courseHandicap: 0), 1, "보기 1점")
        XCTAssertEqual(ScoringEngine.stablefordPoints(hole(4, strokes: 3), courseHandicap: 0), 3, "버디 3점")
        XCTAssertEqual(ScoringEngine.stablefordPoints(hole(4, strokes: 7), courseHandicap: 0), 0, "더블 이상 0점")
        XCTAssertEqual(ScoringEngine.stablefordPoints(hole(4, si: 9, strokes: 5), courseHandicap: 18), 2, "핸디 1타 받으면 네트 파")
        XCTAssertNil(ScoringEngine.stablefordPoints(hole(4, strokes: 0), courseHandicap: 0), "안 친 홀은 점수 없음")
    }

    func testModifiedStablefordPoints() {
        XCTAssertEqual(ScoringEngine.modifiedStablefordPoints(hole(4, strokes: 3), courseHandicap: 0), 2)
        XCTAssertEqual(ScoringEngine.modifiedStablefordPoints(hole(4, strokes: 6), courseHandicap: 0), -3)
        XCTAssertEqual(ScoringEngine.modifiedStablefordPoints(hole(5, strokes: 2), courseHandicap: 0), 8)
    }

    func testTotalsByFormat() {
        var holes = (0..<18).map { _ in hole(4, strokes: 0) }
        holes[0] = HoleData(par: 4, strokeIndex: 7, strokes: 5)
        holes[1] = HoleData(par: 4, strokeIndex: 3, strokes: 4)
        holes[2] = HoleData(par: 3, strokeIndex: 17, strokes: 3)
        XCTAssertEqual(ScoringEngine.total(holes, format: .stroke, courseHandicap: 0), 12)
        XCTAssertEqual(ScoringEngine.total(holes, format: .stableford, courseHandicap: 0), 5, "1 + 2 + 2")
    }

    // MARK: WHS

    private let pars = [4, 4, 3, 5, 4, 4, 3, 4, 5, 4, 3, 4, 5, 4, 4, 3, 5, 4]
    private let indexes = [7, 3, 17, 1, 11, 5, 15, 9, 13, 8, 16, 4, 2, 12, 6, 18, 10, 14]

    func testNetDoubleBogey() {
        XCTAssertEqual(ScoringEngine.netDoubleBogey(HoleData(par: 4, strokeIndex: 5, strokes: 9), courseHandicap: 10), 7)
    }

    func testAdjustedGrossScoreCapsEachHole() {
        let allNines = zip(pars, indexes).map { HoleData(par: $0, strokeIndex: $1, strokes: 9) }
        XCTAssertEqual(ScoringEngine.adjustedGrossScore(allNines, courseHandicap: 0), 108, "모든 홀 더블 보기로 제한")
        XCTAssertEqual(ScoringEngine.adjustedGrossScore(allNines, courseHandicap: 10), 118, "핸디 받는 홀은 +1까지")

        var oneUnplayed = allNines
        oneUnplayed[0].strokes = 0
        XCTAssertEqual(ScoringEngine.adjustedGrossScore(oneUnplayed, courseHandicap: 10), 116, "안 친 홀은 네트 파")
    }

    func testScoreDifferential() {
        XCTAssertEqual(ScoringEngine.scoreDifferential(adjustedGrossScore: 95, courseRating: 73.5, slopeRating: 130), 18.7, accuracy: 0.001)
        XCTAssertEqual(ScoringEngine.scoreDifferential(adjustedGrossScore: 95, courseRating: 73.5, slopeRating: 0), 0, "슬로프 0이면 계산 안 함")
    }

    func testEstimatedHandicapIndex() {
        XCTAssertNil(ScoringEngine.estimatedHandicapIndex(differentials: [10, 12]), "3개 미만은 계산 안 함")
        XCTAssertEqual(ScoringEngine.estimatedHandicapIndex(differentials: [10, 12, 14])!, 8.0, accuracy: 0.001, "3개: 최저값 − 2")
        XCTAssertEqual(ScoringEngine.estimatedHandicapIndex(differentials: [20, 18, 25, 30, 22, 19])!, 17.5, accuracy: 0.001, "6개: 좋은 2개 평균 − 1")
        XCTAssertEqual(ScoringEngine.estimatedHandicapIndex(differentials: (1...20).map(Double.init))!, 4.5, accuracy: 0.001, "20개: 좋은 8개 평균")
        XCTAssertEqual(ScoringEngine.estimatedHandicapIndex(differentials: Array(repeating: 60, count: 20))!, 54.0, accuracy: 0.001, "최대 54")
    }

    // MARK: 통계

    func testGreenInRegulation() {
        XCTAssertEqual(ScoringEngine.isGreenInRegulation(hole(4, strokes: 4, putts: 2)), true)
        XCTAssertEqual(ScoringEngine.isGreenInRegulation(hole(4, strokes: 5, putts: 2)), false)
        XCTAssertEqual(ScoringEngine.isGreenInRegulation(hole(3, strokes: 3, putts: 2)), true)
        XCTAssertNil(ScoringEngine.isGreenInRegulation(hole(4, strokes: 4, putts: 0)), "퍼트를 안 적으면 판단 안 함")
    }

    func testRoundStats() {
        let holes = [
            HoleData(par: 4, strokeIndex: 1, strokes: 4, putts: 2, fairway: .hit),   // 파, GIR
            HoleData(par: 3, strokeIndex: 2, strokes: 2, putts: 1, fairway: .hit),   // 버디 (파3 페어웨이 제외)
            HoleData(par: 5, strokeIndex: 3, strokes: 7, putts: 3, penalties: 1, fairway: .left), // 더블
            HoleData(par: 4, strokeIndex: 4, strokes: 0),                            // 안 친 홀
        ]
        let stats = ScoringEngine.stats(for: holes)
        XCTAssertEqual(stats.holesPlayed, 3)
        XCTAssertEqual(stats.totalStrokes, 13)
        XCTAssertEqual(stats.toPar, 1)
        XCTAssertEqual(stats.totalPutts, 6)
        XCTAssertEqual(stats.penalties, 1)
        XCTAssertEqual(stats.fairwayAttempts, 2)
        XCTAssertEqual(stats.fairwaysHit, 1)
        XCTAssertEqual(stats.girAttempts, 3)
        XCTAssertEqual(stats.greensInRegulation, 2)
        XCTAssertEqual(stats.distribution[.par], 1)
        XCTAssertEqual(stats.distribution[.birdie], 1)
        XCTAssertEqual(stats.distribution[.doubleOrWorse], 1)
        XCTAssertEqual(stats.averageByPar[5]!, 7, accuracy: 0.001)
        XCTAssertEqual(stats.puttsPerHole!, 2, accuracy: 0.001)
    }
}
