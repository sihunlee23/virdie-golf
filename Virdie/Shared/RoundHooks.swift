//
//  RoundHooks.swift
//  Virdie — Shared (iOS 앱, 위젯, watchOS 앱 모두에 체크)
//
//  라운드 데이터가 바뀐 뒤 해야 할 일(위젯 갱신, 워치 전송, Live Activity 갱신)을
//  iOS 앱이 시작할 때 등록해 둡니다. 위젯·워치 프로세스에서는 비어 있어서 아무 일도 하지 않습니다.
//

import Foundation

@MainActor
enum RoundHooks {
    static var onChange: (@MainActor (Round) -> Void)?
}
