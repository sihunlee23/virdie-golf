//
//  WorkoutManager.swift
//  Virdie Watch App 타깃 — 골프 운동 세션
//
//  라운드 중에는 "골프" 운동 세션을 켜 둡니다.
//  - 손목을 내려도 앱이 꺼지지 않음 (스윙 감지·데이터 수집 계속, GPS는 배터리 절약을 위해 끔)
//  - 걷고 친 만큼 활동 링 칼로리가 채워지고, 건강 앱에 골프 운동으로 저장됨
//  라운드를 마치거나 중간 저장하면 바로 끕니다.
//

import Foundation
import HealthKit
import Observation

@MainActor
@Observable
final class WorkoutManager: NSObject {
    static let shared = WorkoutManager()

    private(set) var isRunning = false
    private(set) var activeCalories: Double = 0
    private(set) var heartRate: Double = 0

    @ObservationIgnored private let healthStore = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var isStarting = false

    nonisolated static var configuration: HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .golf
        configuration.locationType = .outdoor
        return configuration
    }

    // MARK: 시작 / 종료

    /// 라운드 화면이 열리면 호출. 이미 켜져 있으면 아무 일도 하지 않음
    func start(with configuration: HKWorkoutConfiguration = WorkoutManager.configuration) {
        guard HKHealthStore.isHealthDataAvailable(), session == nil, !isStarting else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            do {
                try await requestAuthorization()
                let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
                let builder = session.associatedWorkoutBuilder()
                builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore,
                                                             workoutConfiguration: configuration)
                session.delegate = self
                builder.delegate = self
                self.session = session
                self.builder = builder

                let start = Date.now
                session.startActivity(with: start)
                try await builder.beginCollection(at: start)
                isRunning = true
                ShotLocator.shared.keepAlive = true
            } catch {
                print("⚠️ 골프 운동 세션 시작 실패: \(error.localizedDescription)")
                // 권한을 거절해도 라운드 기록은 그대로 가능 (화면이 켜져 있을 때만 GPS)
            }
        }
    }

    /// 라운드를 마치거나 중간 저장하면 호출 → 운동 저장 후 GPS도 끔
    /// - discard: true 면 운동 기록을 건강 앱에 남기지 않음 (저장하지 않고 종료)
    func end(discard: Bool = false) {
        ShotLocator.shared.keepAlive = false
        ShotLocator.shared.stop()
        guard let session, let builder else { return }
        session.end()
        self.session = nil
        self.builder = nil
        isRunning = false
        activeCalories = 0
        Task {
            do {
                try await builder.endCollection(at: .now)
                if discard {
                    builder.discardWorkout()
                } else {
                    _ = try await builder.finishWorkout()
                }
            } catch {
                print("⚠️ 골프 운동 종료 실패: \(error.localizedDescription)")
            }
        }
    }

    private func requestAuthorization() async throws {
        let share: Set<HKSampleType> = [HKQuantityType.workoutType(),
                                        HKQuantityType(.activeEnergyBurned),
                                        HKQuantityType(.distanceWalkingRunning)]
        let read: Set<HKObjectType> = [HKQuantityType(.activeEnergyBurned),
                                       HKQuantityType(.heartRate),
                                       HKQuantityType(.distanceWalkingRunning),
                                       HKObjectType.activitySummaryType()]
        try await healthStore.requestAuthorization(toShare: share, read: read)
    }

    // MARK: 통계 반영

    private func update(_ statistics: HKStatistics) {
        switch statistics.quantityType {
        case HKQuantityType(.activeEnergyBurned):
            activeCalories = statistics.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
        case HKQuantityType(.heartRate):
            let unit = HKUnit.count().unitDivided(by: .minute())
            heartRate = statistics.mostRecentQuantity()?.doubleValue(for: unit) ?? 0
        default:
            break
        }
    }
}

extension WorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {}

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        Task { @MainActor in self.end() }
    }
}

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder,
                                    didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let statistics = collectedTypes.compactMap { $0 as? HKQuantityType }
            .compactMap { workoutBuilder.statistics(for: $0) }
        Task { @MainActor in statistics.forEach(self.update) }
    }
}
