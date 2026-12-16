//  CrashReport.swift
//  Virdie
//
//  앱이 죽었을 때와 중요한 동기화 오류를 Firebase Crashlytics 로 보고.
//  - Xcode 에서 FirebaseCrashlytics 패키지를 앱 타깃에 연결해야 동작하고, 연결 전에는 아무것도 하지 않음
//  - 개발(DEBUG) 빌드는 보고하지 않음 — TestFlight·App Store(Release) 빌드만
//  - 개인정보: 이름·위치·스코어·uid 는 보내지 않음. 어디서 난 오류인지(where)와 오류 자체만

import Foundation
#if canImport(FirebaseCrashlytics)
import FirebaseCrashlytics
#endif

enum CrashReport {
    /// FirebaseApp.configure() 다음에 호출
    static func configure() {
        #if canImport(FirebaseCrashlytics)
        #if DEBUG
        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(false)
        #else
        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(true)
        #endif
        #endif
    }

    /// 앱이 죽지는 않았지만 알아야 할 오류 (예: 같이 기록하기 동기화 실패)
    static func record(_ error: Error, where place: String) {
        #if canImport(FirebaseCrashlytics)
        Crashlytics.crashlytics().log("where: \(place)")
        Crashlytics.crashlytics().record(error: error)
        #endif
        #if DEBUG
        print("⚠️ [\(place)] \(error.localizedDescription)")
        #endif
    }
}
