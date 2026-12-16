//
//  RoundModelTests.swift
//  타수 입력 · 퍼트/벌타 · 홀 이동 · 같이 기록 잠금 · 동반자 기록 검사
//

import SwiftData
import XCTest
@testable import VirdieCore

@MainActor
final class RoundModelTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }

    override func setUp() async throws {
        container = try ModelContainer(for: Round.self, HoleScore.self, Companion.self,
                                       configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    private func makeRound() -> Round {
        let round = CourseTemplate.quickRound(name: "테스트 CC")
        context.insert(round)
        return round
    }

    // MARK: 타수 입력

    func testStrokesStayWithinZeroAndMaximum() {
        let round = makeRound()
        round.adjustCurrentHole(by: -1)
        XCTAssertEqual(round.currentHole?.strokes, 0, "0 아래로 내려가지 않음")
        for _ in 0..<20 { round.adjustCurrentHole(by: 1) }
        XCTAssertEqual(round.currentHole?.strokes, Round.maxStrokesPerHole, "최대 타수에서 멈춤")
    }

    func testLoweringStrokesAlsoLowersPutts() {
        let round = makeRound()
        round.adjustCurrentHole(by: 2)
        round.recordPutt(1)
        round.recordPutt(1)                       // 4타, 2퍼트
        round.adjustCurrentHole(by: -3)           // 1타로
        XCTAssertEqual(round.currentHole?.strokes, 1)
        XCTAssertEqual(round.currentHole?.putts, 1, "퍼트가 타수보다 많을 수 없음")
    }

    func testPuttAndPenaltyMoveStrokesTogether() {
        let round = makeRound()
        round.adjustCurrentHole(by: 1)
        round.recordPenalty(1)
        round.recordPutt(1)
        XCTAssertEqual(round.currentHole?.strokes, 3)
        XCTAssertEqual(round.currentHole?.penalties, 1)
        XCTAssertEqual(round.currentHole?.putts, 1)

        round.recordPutt(-1)
        round.recordPenalty(-1)
        XCTAssertEqual(round.currentHole?.strokes, 1)
        XCTAssertEqual(round.currentHole?.putts, 0)
        XCTAssertEqual(round.currentHole?.penalties, 0)

        round.recordPutt(-1)
        XCTAssertEqual(round.currentHole?.strokes, 1, "퍼트가 없으면 −는 무시")
    }

    func testMoveHoleStaysInRange() {
        let round = makeRound()
        round.moveHole(by: -1)
        XCTAssertEqual(round.currentHoleIndex, 0)
        round.moveHole(by: 30)
        XCTAssertEqual(round.currentHoleIndex, 17)
        XCTAssertEqual(round.currentHole?.number, 18)
    }

    func testToParCountsOnlyPlayedHoles() {
        let round = makeRound()
        round.adjustCurrentHole(by: 5)            // 1번 홀 파4 → +1
        round.moveHole(by: 1)
        round.adjustCurrentHole(by: 3)            // 2번 홀 파4 → -1
        XCTAssertEqual(round.toPar, 0)
        XCTAssertEqual(round.totalStrokes, 8)
        XCTAssertEqual(round.playedHoleCount, 2)
    }

    // MARK: 코스 정보

    func testQuickRoundFallsBackToDefaultsForBadCourseData() {
        let badIndexes = CourseTemplate.quickRound(strokeIndexes: Array(repeating: 1, count: 18))
        context.insert(badIndexes)
        XCTAssertEqual(badIndexes.sortedHoles.map(\.strokeIndex), CourseTemplate.defaultStrokeIndexes,
                       "핸디캡 번호가 1~18이 아니면 기본값")
        let badPars = CourseTemplate.quickRound(pars: [4, 4, 4])
        context.insert(badPars)
        XCTAssertEqual(badPars.pars, CourseTemplate.defaultPars, "파가 18개가 아니면 기본값")
        XCTAssertTrue(badPars.hasValidStrokeIndexes)
    }

    func testStrokeIndexSwapKeepsNumbersUnique() {
        let round = makeRound()
        let first = round.sortedHoles[0]          // 핸디캡 7
        round.setStrokeIndex(1, for: first)       // 1번을 쓰던 홀과 맞바꿈
        XCTAssertEqual(first.strokeIndex, 1)
        XCTAssertTrue(round.hasValidStrokeIndexes, "같은 번호가 두 홀에 생기지 않음")
    }

    // MARK: 같이 기록 잠금

    func testCanEditCompanionRules() {
        let round = makeRound()
        let guest = round.addCompanion(named: "앱 없는 일행")
        let appUser = round.addCompanion(named: "앱 쓰는 일행")
        appUser.isRemoteUser = true

        XCTAssertTrue(round.canEdit(guest), "혼자 기록: 모두 수정 가능")
        XCTAssertTrue(round.canEdit(appUser))

        round.remoteGameID = "game-1"             // 같이 기록하기
        round.isLeader = true
        XCTAssertTrue(round.canEdit(guest), "리더는 대신 기록하는 일행을 고칠 수 있음")
        XCTAssertFalse(round.canEdit(appUser), "자기 앱으로 기록하는 일행은 리더도 못 고침")

        round.isLeader = false
        XCTAssertFalse(round.canEdit(guest), "참가자는 리더가 대신 기록하는 일행을 못 고침")
        XCTAssertFalse(round.canEdit(appUser))
    }

    // MARK: 동반자 기록

    func testCompanionScoresAreClamped() {
        let round = makeRound()
        let mate = round.addCompanion(named: "민수")
        mate.setStrokes(20, at: 0)
        XCTAssertEqual(mate.strokes(at: 0), Round.maxStrokesPerHole)
        mate.setPutts(3, at: 0)
        mate.setStrokes(2, at: 0)
        XCTAssertEqual(mate.putts(at: 0), 2, "퍼트가 타수보다 많을 수 없음")
        mate.setStrokes(-1, at: 1)
        XCTAssertEqual(mate.strokes(at: 1), 0)
        XCTAssertEqual(mate.strokes(at: 40), 0, "없는 홀은 0")
    }

    func testCompanionToPar() {
        let round = makeRound()
        let mate = round.addCompanion(named: "지영")
        mate.setStrokes(5, at: 0)                 // 파4 +1
        mate.setStrokes(3, at: 2)                 // 파3 0
        XCTAssertEqual(mate.toPar(pars: round.pars), 1)
        XCTAssertEqual(mate.playedHoleCount, 2)
    }
}
