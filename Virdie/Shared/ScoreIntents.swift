//
//  ScoreIntents.swift
//  Virdie — Shared (iOS 앱 + 위젯 익스텐션 타깃 모두에 체크)
//
//  홈 화면 위젯, 잠금 화면/다이나믹 아일랜드(Live Activity)의 버튼이 실행하는 동작.
//  LiveActivityIntent로 선언했기 때문에 어디서 눌러도 "앱 프로세스"에서 실행됩니다
//  (앱이 꺼져 있으면 백그라운드에서 잠깐 깨어남). 그래서 저장 후 위젯 갱신,
//  워치 전송, Live Activity 갱신을 한 번에 처리할 수 있습니다.
//

import AppIntents
import SwiftData
import WidgetKit

/// 인텐트 공통 처리: 진행 중 라운드를 찾아 바꾸고 저장한 뒤 후속 작업 실행
@MainActor
private func updateActiveRound(_ change: (Round) -> Void) throws {
    let context = SharedStore.container.mainContext
    guard let round = try RoundRepository.activeRound(in: context) else { return }
    change(round)
    try context.save()
    if let onChange = RoundHooks.onChange {
        onChange(round)          // 앱 프로세스: 위젯 + 워치 + Live Activity
    } else {
        WidgetCenter.shared.reloadAllTimelines()
    }
}

struct AdjustStrokesIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "타수 조정"
    /// 잠금 화면(Live Activity)에서 잠금 해제 없이 실행 허용
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static let description = IntentDescription("진행 중인 라운드의 현재 홀 타수를 늘리거나 줄입니다.")

    @Parameter(title: "증감", default: 1)
    var delta: Int

    init() {}
    init(delta: Int) { self.delta = delta }

    @MainActor
    func perform() async throws -> some IntentResult {
        try updateActiveRound { $0.adjustCurrentHole(by: delta) }
        return .result()
    }
}

struct AdjustPuttsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "퍼팅 수 조정"
    /// 잠금 화면(Live Activity)에서 잠금 해제 없이 실행 허용
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "증감", default: 1)
    var delta: Int

    init() {}
    init(delta: Int) { self.delta = delta }

    @MainActor
    func perform() async throws -> some IntentResult {
        try updateActiveRound { $0.recordPutt(delta) }
        return .result()
    }
}

struct MoveHoleIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "홀 이동"
    /// 잠금 화면(Live Activity)에서 잠금 해제 없이 실행 허용
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "이동", default: 1)
    var delta: Int

    init() {}
    init(delta: Int) { self.delta = delta }

    @MainActor
    func perform() async throws -> some IntentResult {
        try updateActiveRound { $0.moveHole(by: delta) }
        return .result()
    }
}
