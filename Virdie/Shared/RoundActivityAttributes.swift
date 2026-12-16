//
//  RoundActivityAttributes.swift
//  Virdie — Shared (iOS 앱 + 위젯 익스텐션 타깃에 체크. 워치에는 넣지 않음)
//
//  Live Activity(잠금 화면·다이나믹 아일랜드)에 보여 줄 데이터 형식.
//

#if os(iOS)
import ActivityKit
import Foundation

nonisolated struct RoundActivityAttributes: ActivityAttributes {
    /// 라운드 중 계속 바뀌는 값
    nonisolated struct ContentState: Codable, Hashable {
        var holeNumber: Int
        var holeCount: Int
        var par: Int
        var strokes: Int
        var putts: Int
        var totalStrokes: Int
        var toPar: Int

        var diff: Int { strokes - par }
        var isFirstHole: Bool { holeNumber <= 1 }
        var isLastHole: Bool { holeNumber >= holeCount }
    }

    /// 라운드 동안 바뀌지 않는 값
    var roundID: UUID
    var courseName: String
}

extension RoundActivityAttributes.ContentState {
    @MainActor
    init(round: Round) {
        let hole = round.currentHole
        holeNumber = hole?.number ?? 1
        holeCount = round.sortedHoles.count
        par = hole?.par ?? 4
        strokes = hole?.strokes ?? 0
        putts = hole?.putts ?? 0
        totalStrokes = round.totalStrokes
        toPar = round.toPar
    }

    static let sample = RoundActivityAttributes.ContentState(
        holeNumber: 7, holeCount: 18, par: 4, strokes: 4, putts: 2, totalStrokes: 31, toPar: 4)
    static let birdieSample = RoundActivityAttributes.ContentState(
        holeNumber: 7, holeCount: 18, par: 4, strokes: 3, putts: 1, totalStrokes: 30, toPar: 3)
}
#endif
