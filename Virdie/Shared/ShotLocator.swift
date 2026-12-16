//
//  ShotLocator.swift
//  Virdie — Shared (iOS 앱, watchOS 앱. 위젯 타깃에는 넣지 마세요)
//
//  라운드 화면이 켜져 있는 동안만 GPS를 받아서
//  - 그린까지 남은 거리 표시
//  - +를 누른 순간의 위치(샷 위치) 기록
//  에 씁니다. 화면이 꺼지거나 라운드 화면을 벗어나면 GPS를 끕니다 (배터리 절약).
//  워치도 마찬가지: 운동 세션 중이라도 손목을 내리면 GPS를 끄고, 손목을 들면 다시 켭니다.
//  (단, +를 누른 직후 위치를 기다리는 중이면 그 위치를 받을 때까지(최대 16초) 기다렸다가 끔)
//

import CoreLocation
import Foundation
import Observation

@MainActor
@Observable
final class ShotLocator: NSObject, CLLocationManagerDelegate {
    static let shared = ShotLocator()

    /// 가장 최근 위치 (정확도가 너무 나쁜 값은 버림)
    private(set) var latest: CLLocation?
    private(set) var isRunning = false
    private(set) var isDenied = false
    /// 워치 운동 세션 중이면 true (지금은 상태 표시용 — 손목을 내리면 운동 중이어도 GPS를 끔)
    @ObservationIgnored var keepAlive = false
    /// 화면이 꺼졌지만 기다리는 샷 위치가 있어서 잠시 켜 두는 중
    @ObservationIgnored private var stopWhenIdle = false
    /// 화면이 꺼진 시각 (잠깐 내렸다 다시 보는 경우를 위해 바로 끄지 않고 잠시 유지)
    @ObservationIgnored private var inactiveSince: Date?
    /// 최근 위치들 (흔들림을 줄이기 위해 몇 개를 평균)
    @ObservationIgnored private var recent: [CLLocation] = []
    /// 화면이 꺼진 뒤 GPS를 유지하는 시간 (초) — 치고 바로 다시 보면 거리가 즉시 나오도록
    private let graceSeconds: TimeInterval = 45

    private let manager = CLLocationManager()
    /// 위치가 아직 없을 때 + 를 누르면, 좋은 위치가 들어오는 즉시 기록
    @ObservationIgnored private var pending: [(deadline: Date, apply: (GeoPoint) -> Void)] = []

    /// 이 정도면 샷 위치로 믿을 만함 (m)
    private let goodAccuracy: CLLocationAccuracy = 25
    /// 이 시간 안의 위치면 새로 받지 않고 재사용 (초)
    private let freshSeconds: TimeInterval = 8

    override private init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 3   // 3m 이상 움직였을 때만 갱신
        #if os(iOS)
        manager.activityType = .otherNavigation
        manager.pausesLocationUpdatesAutomatically = false
        #endif
    }

    // MARK: 켜기 / 끄기

    func start() {
        stopWhenIdle = false
        guard !isRunning else { return }
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            isDenied = true
            return
        default:
            break
        }
        isRunning = true
        manager.startUpdatingLocation()
    }

    /// 화면이 켜지고 꺼질 때 호출 (아이폰·워치 공통)
    /// - 켜짐: 최고 정확도, 3m마다 갱신
    /// - 꺼짐: GPS 끔 (기다리는 샷 위치가 있으면 받은 뒤에 끔)
    func sceneChanged(isActive: Bool) {
        if isActive {
            inactiveSince = nil
            setLowPower(false)
            start()
        } else {
            // 바로 끄지 않고 45초 유지 → 그 사이 다시 보면 거리가 바로 나옴. 그 뒤에 끔
            let since = Date.now
            inactiveSince = since
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(self?.graceSeconds ?? 45))
                guard let self, self.inactiveSince == since else { return }
                self.stopWhenIdleFinished()
            }
        }
    }

    private func stopWhenIdleFinished() {
        guard isRunning else { return }
        guard !pending.isEmpty else {
            stop()
            return
        }
        stopWhenIdle = true
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(16))
            guard let self, self.stopWhenIdle else { return }
            self.stop()
        }
    }

    private func setLowPower(_ low: Bool) {
        manager.desiredAccuracy = low ? kCLLocationAccuracyNearestTenMeters : kCLLocationAccuracyBest
        manager.distanceFilter = low ? 10 : 3
    }

    func stop() {
        stopWhenIdle = false
        guard isRunning else { return }
        isRunning = false
        manager.stopUpdatingLocation()
        pending.removeAll()
    }

    // MARK: 거리

    var currentPoint: GeoPoint? { point(maxAge: 60) }

    /// 정확하고 최신인 위치가 있는지 (그린과의 거리로 판단해도 될 만큼)
    func hasGoodFix(maxAge: TimeInterval, accuracy: CLLocationAccuracy) -> Bool {
        guard let latest else { return false }
        return latest.timestamp.timeIntervalSinceNow > -maxAge
            && latest.horizontalAccuracy >= 0 && latest.horizontalAccuracy <= accuracy
    }

    /// 마지막 위치가 15초보다 오래됐으면 true → 화면에 '갱신 중' 표시
    var isStale: Bool {
        guard let latest else { return true }
        return latest.timestamp.timeIntervalSinceNow < -15
    }

    /// 최근 10초 위치들을 정확도로 가중 평균 → 서 있을 때 숫자가 들쭉날쭉하지 않게
    private var smoothedPoint: GeoPoint? {
        let fresh = recent.filter { $0.timestamp.timeIntervalSinceNow > -10 }
        guard fresh.count >= 2 else { return currentPoint }
        var lat = 0.0, lon = 0.0, total = 0.0
        for fix in fresh {
            let w = 1 / max(fix.horizontalAccuracy * fix.horizontalAccuracy, 1)
            lat += fix.coordinate.latitude * w
            lon += fix.coordinate.longitude * w
            total += w
        }
        return GeoPoint(lat: lat / total, lon: lon / total)
    }

    /// 이 시간(초) 안에 받은 마지막 위치. 손목을 내려 GPS가 꺼져 있어도 근처에 있다고 볼 때 사용
    func point(maxAge: TimeInterval) -> GeoPoint? {
        guard let latest, latest.timestamp.timeIntervalSinceNow > -maxAge else { return nil }
        return GeoPoint(lat: latest.coordinate.latitude, lon: latest.coordinate.longitude)
    }

    /// 마지막 위치 기준 그린까지(m) — 스윙·퍼트 제안 판단용 (화면 표시는 distance(to:))
    func lastKnownDistance(to green: GeoPoint?, maxAge: TimeInterval = 300) -> Int? {
        guard let green, let here = point(maxAge: maxAge) else { return nil }
        let meters = here.distance(to: green)
        guard meters < 1500 else { return nil }
        return Int(meters.rounded())
    }

    /// 그린 앞·뒤 추정 — 그린 깊이를 몰라서 가운데에서 앞뒤로 이만큼(m)으로 봄 (국내 그린 깊이 대략 20~30m)
    static let greenHalfDepth = 12

    /// 그린 앞·뒤까지(m, 추정). 그린 근처(20m 이내)거나 거리를 모르면 nil
    func frontBack(to green: GeoPoint?) -> (front: Int, back: Int)? {
        guard let center = distance(to: green), center > 20 else { return nil }
        return (center - Self.greenHalfDepth, center + Self.greenHalfDepth)
    }

    /// 현재 위치에서 그린까지(m). 그린 정보나 위치가 없으면 nil → 화면에는 "–"
    func distance(to green: GeoPoint?) -> Int? {
        guard let green, let here = smoothedPoint else { return nil }
        let meters = here.distance(to: green)
        guard meters < 1500 else { return nil }   // 다른 홀/골프장 밖이면 표시하지 않음
        return Int(meters.rounded())
    }

    // MARK: 샷 위치 도장

    /// + 를 누른 순간의 위치를 기록. 최근 위치가 좋으면 바로, 아니면 15초 안에 들어오는 좋은 위치로 기록
    func stamp(_ apply: @escaping (GeoPoint) -> Void) {
        if !isRunning { start() }
        if let latest,
           latest.timestamp.timeIntervalSinceNow > -freshSeconds,
           latest.horizontalAccuracy >= 0, latest.horizontalAccuracy <= goodAccuracy {
            apply(Self.point(latest))
            return
        }
        // 연속 갱신이 켜져 있으므로 다음 좋은 위치가 들어오면 기록됨
        pending.append((Date.now.addingTimeInterval(15), apply))
    }

    private static func point(_ location: CLLocation) -> GeoPoint {
        GeoPoint(lat: location.coordinate.latitude, lon: location.coordinate.longitude, time: location.timestamp)
    }

    private func handle(_ location: CLLocation) {
        guard location.horizontalAccuracy >= 0, location.horizontalAccuracy <= 65 else { return }
        latest = location
        recent.append(location)
        recent.removeAll { $0.timestamp.timeIntervalSinceNow < -12 }
        // 많이 움직였으면(걷는 중) 평균에서 예전 위치를 빼서 늦게 따라오지 않게
        if let first = recent.first, location.distance(from: first) > 15 { recent = [location] }
        let now = Date.now
        pending.removeAll { $0.deadline < now }
        guard location.horizontalAccuracy <= goodAccuracy, !pending.isEmpty else { return }
        let waiting = pending
        pending.removeAll()
        waiting.forEach { $0.apply(Self.point(location)) }
        if stopWhenIdle { stop() }   // 화면이 꺼진 뒤 기다리던 위치를 받았으면 이제 끔
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in self.handle(location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.isDenied = status == .denied || status == .restricted
            if self.isRunning, status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.startUpdatingLocation()
            }
        }
    }
}
