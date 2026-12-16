//
//  SchemaVersions.swift
//  Virdie — Shared (iOS 앱, 위젯, watchOS 앱 공통)
//
//  저장 데이터 구조의 "버전 기록"입니다. 업데이트에서 모델(Round·HoleScore·Companion)을 바꿔도
//  기존 사용자의 기록이 안전하게 새 구조로 옮겨지도록 합니다.
//
//  ✅ 모델을 바꿀 때 규칙
//   1. 새 속성은 반드시 기본값을 주거나 옵셔널로 (iCloud 동기화 조건이기도 함)
//      → 이런 변경은 자동(가벼운) 이전이라 아래에 버전을 안 늘려도 됨
//   2. 속성 이름 변경·삭제·타입 변경처럼 큰 변경을 할 때만:
//      - 지금 모델을 그대로 복사해 `enum VirdieSchemaV1` 안에 넣어 "옛 구조"로 얼려 두고
//      - `VirdieSchemaV2`(새 구조)를 만들고
//      - `VirdieMigrationPlan.schemas` 에 V2 추가, `stages` 에 V1 → V2 단계 추가
//      - SharedStore.schema 를 V2로
//   3. iCloud를 켠 뒤에는 속성 삭제·이름 변경을 피하고 "추가"만 하는 게 안전 (다른 기기가 옛 버전일 수 있음)
//

import Foundation
import SwiftData

/// 버전 1 (2026-12, 빌드 4 기준 구조)
nonisolated enum VirdieSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [Round.self, HoleScore.self, Companion.self] }
}

/// 버전 간 이전 계획 — 지금은 버전이 하나라 단계 없음
nonisolated enum VirdieMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [VirdieSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
