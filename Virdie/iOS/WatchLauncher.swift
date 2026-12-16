//
//  WatchLauncher.swift
//  Virdie iOS 앱 타깃 — 아이폰에서 라운드를 시작하면 워치 앱을 깨워 골프 운동 시작
//

import Foundation
import HealthKit
import WatchConnectivity

enum WatchLauncher {
    private static let healthStore = HKHealthStore()

    /// 워치에 Virdie가 설치돼 있으면 워치 앱을 열고 골프 운동 세션을 시작
    @MainActor
    static func startGolfWorkoutOnWatch() {
        let status = WatchLaunchStatus.shared
        guard HKHealthStore.isHealthDataAvailable(), WCSession.isSupported() else { return status.set(.noWatch) }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired else { return status.set(.noWatch) }
        guard session.isWatchAppInstalled else { return status.set(.notInstalled) }
        // 이미 워치 앱이 켜져 있으면 다시 깨울 필요 없음
        if session.isReachable { return status.set(.started) }
        status.set(.launching)

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .golf
        configuration.locationType = .outdoor
        healthStore.startWatchApp(with: configuration) { success, error in
            if let error { print("⚠️ 워치 앱 실행 실패: \(error.localizedDescription)") }
            Task { @MainActor in
                WatchLaunchStatus.shared.set(success && error == nil ? .started : .failed)
            }
        }
    }
}
