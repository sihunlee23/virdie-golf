//
//  SyncMergeTests.swift
//  아이폰 ↔ 워치 동기화 병합 (RoundPayload.merge) 검사
//  규칙: 홀마다 나중에 고친 쪽이 이김, 그린 위치·코스 키는 비어 있으면 채움
//

import SwiftData
import XCTest
@testable import VirdieCore

@MainActor
final class SyncMergeTests: XCTestCase {

    /// 테스트 동안 저장소가 사라지지 않게 붙잡아 둠
    private var containers: [ModelContainer] = []

    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(for: Round.self, HoleScore.self, Companion.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        containers.append(container)
        return ModelContext(container)
    }

    /// 아이폰(로컬)과 워치(원격)에 같은 라운드를 만들어 둠
    private func makePair() throws -> (local: Round, localContext: ModelContext, remote: Round) {
        let id = UUID()
        let localContext = try makeContext()
        let local = Round(id: id, courseName: "테스트 CC",
                          pars: CourseTemplate.defaultPars, strokeIndexes: CourseTemplate.defaultStrokeIndexes)
        localContext.insert(local)
        try localContext.save()

        let remoteContext = try makeContext()
        let remote = Round(id: id, courseName: "테스트 CC",
                           pars: CourseTemplate.defaultPars, strokeIndexes: CourseTemplate.defaultStrokeIndexes)
        remoteContext.insert(remote)
        return (local, localContext, remote)
    }

    func testNewerRemoteHoleWins() throws {
        let (local, context, remote) = try makePair()
        let base = Date(timeIntervalSince1970: 1_800_000_000)

        local.sortedHoles[0].strokes = 4
        local.sortedHoles[0].updatedAt = base
        remote.sortedHoles[0].strokes = 6
        remote.sortedHoles[0].putts = 2
        remote.sortedHoles[0].updatedAt = base.addingTimeInterval(10)   // 워치가 나중에 고침

        try RoundPayload(remote).merge(into: context)
        XCTAssertEqual(local.sortedHoles[0].strokes, 6)
        XCTAssertEqual(local.sortedHoles[0].putts, 2)
    }

    func testOlderRemoteHoleIsIgnored() throws {
        let (local, context, remote) = try makePair()
        let base = Date(timeIntervalSince1970: 1_800_000_000)

        local.sortedHoles[1].strokes = 5
        local.sortedHoles[1].updatedAt = base.addingTimeInterval(10)    // 아이폰이 나중에 고침
        remote.sortedHoles[1].strokes = 3
        remote.sortedHoles[1].updatedAt = base

        try RoundPayload(remote).merge(into: context)
        XCTAssertEqual(local.sortedHoles[1].strokes, 5, "오래된 값이 새 값을 덮어쓰지 않음")
    }

    func testGreenLocationFillsWhenMissingEvenIfOlder() throws {
        let (local, context, remote) = try makePair()
        local.sortedHoles[2].updatedAt = .now
        remote.sortedHoles[2].greenLat = 36.4
        remote.sortedHoles[2].greenLon = 127.4
        remote.sortedHoles[2].courseKey = "test/전반/3"
        remote.sortedHoles[2].updatedAt = .distantPast

        try RoundPayload(remote).merge(into: context)
        XCTAssertEqual(local.sortedHoles[2].greenLat, 36.4)
        XCTAssertEqual(local.sortedHoles[2].courseKey, "test/전반/3")
    }

    func testMergeCreatesRoundThatDoesNotExistYet() throws {
        let context = try makeContext()
        let remoteContext = try makeContext()
        let remote = CourseTemplate.quickRound(name: "워치에서 시작")
        remoteContext.insert(remote)
        remote.sortedHoles[0].strokes = 5
        remote.sortedHoles[0].updatedAt = .now

        try RoundPayload(remote).merge(into: context)
        let saved = try RoundRepository.round(id: remote.id, in: context)
        XCTAssertNotNil(saved, "워치에서 시작한 라운드가 아이폰에 생김")
        XCTAssertEqual(saved?.courseName, "워치에서 시작")
        XCTAssertEqual(saved?.sortedHoles.count, 18)
        XCTAssertEqual(saved?.sortedHoles[0].strokes, 5)
    }

    func testPayloadSurvivesJSONRoundTrip() throws {
        let (_, _, remote) = try makePair()
        remote.sortedHoles[0].strokes = 4
        remote.sortedHoles[0].shots = [GeoPoint(lat: 36.1, lon: 127.1), GeoPoint(lat: 36.1005, lon: 127.1)]
        let data = try JSONEncoder().encode(RoundPayload(remote))
        let decoded = try JSONDecoder().decode(RoundPayload.self, from: data)
        XCTAssertEqual(decoded.id, remote.id)
        XCTAssertEqual(decoded.holes.count, 18)
        XCTAssertEqual(decoded.holes[0].strokes, 4)
        XCTAssertEqual(decoded.holes[0].shots?.count, 2)
    }
}
