//
//  LiveActivityManager.swift
//  Virdie iOS 앱 타깃
//
//  진행 중인 라운드에 맞춰 Live Activity를 시작·갱신·종료합니다.
//  - 시작: 앱이 화면에 떠 있을 때만 가능 (새 라운드 시작, 앱으로 돌아올 때)
//  - 갱신: 앱, 위젯 버튼, 잠금 화면 버튼, 워치 입력 어디서 바뀌어도 반영
//  - 종료: 라운드를 종료하거나 삭제하면 사라짐
//

import ActivityKit
import Foundation

@MainActor
enum LiveActivityManager {
    private typealias RoundActivity = Activity<RoundActivityAttributes>

    /// 라운드 상태에 맞게 Live Activity를 맞춥니다. 진행 중 라운드가 없으면 nil을 넘기세요.
    static func sync(_ round: Round?) {
        guard let round, round.isActive else {
            print("[LiveActivity] 진행 중 라운드 없음 → 모두 종료")
            endAll()
            return
        }

        let state = RoundActivityAttributes.ContentState(round: round)
        let content = ActivityContent(state: state, staleDate: nil)

        // 다른 라운드의 Live Activity가 남아 있으면 정리
        for activity in RoundActivity.activities where activity.attributes.roundID != round.id {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }

        if let activity = RoundActivity.activities.first(where: { $0.attributes.roundID == round.id }) {
            print("[LiveActivity] 갱신: \(state.holeNumber)번 홀 \(state.strokes)타")
            Task { await activity.update(content) }
        } else {
            let enabled = ActivityAuthorizationInfo().areActivitiesEnabled
            print("[LiveActivity] 시작 시도 — 허용 여부: \(enabled)")
            guard enabled else { return }
            let attributes = RoundActivityAttributes(roundID: round.id, courseName: round.courseName)
            // 백그라운드에서는 시작이 거절될 수 있음 — 앱이 다시 활성화될 때 다시 시도됨
            do {
                let activity = try RoundActivity.request(attributes: attributes, content: content)
                print("[LiveActivity] 시작 성공: \(activity.id)")
            } catch {
                print("[LiveActivity] 시작 실패: \(error)")
            }
        }
    }

    static func endAll() {
        for activity in RoundActivity.activities {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
