//
//  CourseCatalog.swift
//  Virdie iOS 앱 타깃 — 골프장 DB
//
//  - 기본 DB: 앱에 들어 있는 Courses.json (대전·충청부터 채워 나감)
//  - 내 코스: 사용자가 라운드를 시작하며 저장한 골프장 (Documents/my-courses.json)
//  - 한 골프장은 여러 개의 "9홀 코스"로 이루어짐 (18홀 = 2개, 27홀 = 3개, 36홀 = 4개)
//    라운드를 시작할 때 전반/후반 9홀 코스를 골라 18홀을 만듭니다.
//

import CoreLocation
import Foundation
import MapKit
import Observation

// MARK: - 데이터 형식 (Courses.json과 같은 모양)

struct CourseHole: Codable, Hashable, Sendable {
    var par: Int
    /// 스코어카드의 핸디캡(난이도 순위). 9홀 기준(1~9)이든 18홀 기준(1~18)이든 그대로 적으면 됩니다.
    var hcp: Int?
    /// 화이트 티 기준 거리(m)
    var distance: Int?
}

struct CourseNine: Codable, Hashable, Identifiable, Sendable {
    var name: String
    var holes: [CourseHole]
    var id: String { name }
    var par: Int { holes.reduce(0) { $0 + $1.par } }
}

struct GolfClub: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var aliases: [String]?
    var region: String?
    var address: String?
    var latitude: Double?
    var longitude: Double?
    var nines: [CourseNine]
    /// 사용자가 직접 저장한 코스면 true
    var isMine: Bool?
    /// 실제 스코어카드로 확인을 마친 코스면 true (Courses.json)
    var verified: Bool?
    /// 확인 전 표시가 필요한지 (내가 저장한 코스는 제외)
    var needsCheck: Bool { verified != true && isMine != true }

    var location: CLLocation? {
        guard let latitude, let longitude else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }

    var holeCount: Int { nines.reduce(0) { $0 + $1.holes.count } }
    var needsNineChoice: Bool { nines.count > 2 }

    /// 이름 비교용 (공백·CC·컨트리클럽 등 제거)
    var searchKeys: [String] {
        ([name] + (aliases ?? [])).map(GolfClub.normalize)
    }

    static func normalize(_ text: String) -> String {
        var s = text.lowercased()
        for word in ["컨트리클럽", "컨트리 클럽", "골프클럽", "골프 클럽", "골프앤리조트", "골프&리조트",
                     "골프리조트", "골프장", "country club", "golf club", "golf resort",
                     "cc", "gc", "c.c", "g.c", "(", ")", " ", "·", "-", "&"] {
            s = s.replacingOccurrences(of: word, with: "")
        }
        return s
    }

    /// 전반·후반 9홀 코스로 18홀 구성
    func layout(front: Int, back: Int) -> CourseLayout? {
        guard nines.indices.contains(front), nines.indices.contains(back),
              nines[front].holes.count == 9, nines[back].holes.count == 9 else { return nil }
        let frontNine = nines[front], backNine = nines[back]
        let holes = frontNine.holes + backNine.holes
        let title = nines.count > 2 ? "\(frontNine.name) → \(backNine.name)" : nil
        return CourseLayout(
            courseName: title.map { "\(name) (\($0))" } ?? name,
            pars: holes.map(\.par),
            strokeIndexes: Self.strokeIndexes(front: frontNine.holes, back: backNine.holes),
            distances: holes.contains { $0.distance != nil } ? holes.map(\.distance) : nil
        )
    }

    /// 핸디캡 합치기
    /// - 18홀 값이 1~18로 딱 맞으면 그대로
    /// - 아니면 9홀 안에서의 순위를 구해 전반은 홀수(1,3,5…), 후반은 짝수(2,4,6…)로 배정
    static func strokeIndexes(front: [CourseHole], back: [CourseHole]) -> [Int]? {
        let all = (front + back).compactMap(\.hcp)
        guard all.count == 18 else { return nil }
        if Set(all) == Set(1...18) { return all }

        func ranks(_ holes: [CourseHole]) -> [Int] {
            let order = holes.indices.sorted { (holes[$0].hcp ?? 99, $0) < (holes[$1].hcp ?? 99, $1) }
            var result = Array(repeating: 0, count: holes.count)
            for (rank, index) in order.enumerated() { result[index] = rank + 1 }
            return result
        }
        return ranks(front).map { $0 * 2 - 1 } + ranks(back).map { $0 * 2 }
    }
}

struct CourseLayout: Equatable {
    var courseName: String
    var pars: [Int]
    var strokeIndexes: [Int]?
    var distances: [Int?]?
}

// MARK: - 카탈로그

@MainActor
@Observable
final class CourseCatalog {
    static let shared = CourseCatalog()

    /// 앱에 들어 있는 원본 DB
    private(set) var bundledOriginal: [GolfClub] = []
    private(set) var mine: [GolfClub] = []
    /// 사용자가 고친 파: "골프장id/9홀코스이름" → 9개 파
    private(set) var corrections: [String: [Int]] = [:]

    /// 사용자 수정이 반영된 DB
    var bundled: [GolfClub] { bundledOriginal.map(applyingCorrections) }
    var all: [GolfClub] { mine.map(applyingCorrections) + bundled }

    private init() {
        bundledOriginal = Self.loadBundled()
        mine = Self.loadMine()
        corrections = Self.loadCorrections()
    }

    // MARK: 사용자 수정 (틀린 파 고치기)

    func club(id: String) -> GolfClub? {
        all.first { $0.id == id }
    }

    func hasCorrections(_ clubID: String) -> Bool {
        corrections.keys.contains { $0.hasPrefix(clubID + "/") }
    }

    /// 9홀 코스의 파를 고쳐 저장. 원래 값과 같으면 수정 기록을 지움
    func saveCorrection(clubID: String, nineName: String, pars: [Int]) {
        guard pars.count == 9 else { return }
        let key = "\(clubID)/\(nineName)"
        let original = (bundledOriginal + mine).first { $0.id == clubID }?
            .nines.first { $0.name == nineName }?.holes.map(\.par)
        corrections[key] = (original == pars) ? nil : pars
        persistCorrections()
    }

    func resetCorrections(_ clubID: String) {
        corrections = corrections.filter { !$0.key.hasPrefix(clubID + "/") }
        persistCorrections()
    }

    private func applyingCorrections(_ club: GolfClub) -> GolfClub {
        var copy = club
        for index in copy.nines.indices {
            guard let pars = corrections["\(club.id)/\(copy.nines[index].name)"],
                  pars.count == copy.nines[index].holes.count else { continue }
            for hole in pars.indices { copy.nines[index].holes[hole].par = pars[hole] }
        }
        return copy
    }

    private static var correctionsURL: URL {
        URL.documentsDirectory.appending(path: "course-corrections.json")
    }

    private static func loadCorrections() -> [String: [Int]] {
        guard let data = try? Data(contentsOf: correctionsURL) else { return [:] }
        return (try? JSONDecoder().decode([String: [Int]].self, from: data)) ?? [:]
    }

    private func persistCorrections() {
        try? JSONEncoder().encode(corrections).write(to: Self.correctionsURL, options: .atomic)
    }

    private static func loadBundled() -> [GolfClub] {
        guard let url = Bundle.main.url(forResource: "Courses", withExtension: "json") else {
            print("⚠️ Courses.json이 앱에 포함되지 않았어요")
            return []
        }
        do {
            return try JSONDecoder().decode([GolfClub].self, from: Data(contentsOf: url))
        } catch {
            print("⚠️ Courses.json 읽기 실패: \(error)")
            return []
        }
    }

    private static var mineURL: URL {
        URL.documentsDirectory.appending(path: "my-courses.json")
    }

    private static func loadMine() -> [GolfClub] {
        guard let data = try? Data(contentsOf: mineURL) else { return [] }
        return (try? JSONDecoder().decode([GolfClub].self, from: data)) ?? []
    }

    func search(_ text: String) -> [GolfClub] {
        let key = GolfClub.normalize(text)
        guard !key.isEmpty else { return all }
        return all.filter { club in
            club.searchKeys.contains { $0.contains(key) } || (club.address ?? "").contains(text)
        }
    }

    func club(matchingName name: String) -> GolfClub? {
        let key = GolfClub.normalize(name)
        guard !key.isEmpty else { return nil }
        return all.first { club in club.searchKeys.contains { $0 == key || $0.contains(key) || key.contains($0) } }
    }

    /// 좌표가 있는 골프장 중 가장 가까운 곳 (반경 안에 있을 때만)
    func nearest(to location: CLLocation, within meters: CLLocationDistance = 2500) -> GolfClub? {
        all.compactMap { club -> (GolfClub, CLLocationDistance)? in
            guard let clubLocation = club.location else { return nil }
            let distance = clubLocation.distance(from: location)
            return distance <= meters ? (club, distance) : nil
        }
        .min { $0.1 < $1.1 }?.0
    }

    /// 직접 입력한 파로 "내 코스" 저장 (같은 이름이면 덮어씀)
    func saveMine(name: String, pars: [Int], location: CLLocation?) {
        guard pars.count == 18 else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let club = GolfClub(
            id: "mine-\(GolfClub.normalize(trimmed))",
            name: trimmed,
            region: "내 코스",
            latitude: location?.coordinate.latitude,
            longitude: location?.coordinate.longitude,
            nines: [
                CourseNine(name: "전반", holes: pars.prefix(9).map { CourseHole(par: $0) }),
                CourseNine(name: "후반", holes: pars.suffix(9).map { CourseHole(par: $0) }),
            ],
            isMine: true
        )
        mine.removeAll { $0.id == club.id }
        mine.insert(club, at: 0)
        persistMine()
    }

    func deleteMine(_ club: GolfClub) {
        mine.removeAll { $0.id == club.id }
        persistMine()
    }

    private func persistMine() {
        do {
            try JSONEncoder().encode(mine).write(to: Self.mineURL, options: .atomic)
        } catch {
            print("⚠️ 내 코스 저장 실패: \(error)")
        }
    }
}

// MARK: - 현재 위치 → 골프장 찾기

@MainActor
final class CourseLocator: NSObject, CLLocationManagerDelegate {
    static let shared = CourseLocator()

    enum Result {
        /// DB에 있는 골프장
        case known(GolfClub)
        /// 지도에는 골프장이 있지만 DB에는 없음 (이름만 채워 줌)
        case unknown(name: String)
        case none
        case denied
    }

    private let manager = CLLocationManager()
    private var waiters: [CheckedContinuation<CLLocation?, Never>] = []
    private(set) var lastLocation: CLLocation?

    override private init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// 아직 위치 권한을 물어보지 않은 상태
    var needsPermission: Bool { manager.authorizationStatus == .notDetermined }

    var isDenied: Bool {
        let status = manager.authorizationStatus
        return status == .denied || status == .restricted
    }

    func findNearbyClub() async -> Result {
        guard let location = await currentLocation() else { return isDenied ? .denied : .none }

        // 1) 좌표가 있는 DB 골프장
        if let club = CourseCatalog.shared.nearest(to: location) { return .known(club) }

        // 2) Apple 지도에서 근처 골프장 이름을 찾아 DB와 이름으로 맞춰 봄
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = "골프장"
        request.region = MKCoordinateRegion(center: location.coordinate,
                                            latitudinalMeters: 4000, longitudinalMeters: 4000)
        request.resultTypes = .pointOfInterest
        guard let response = try? await MKLocalSearch(request: request).start() else { return .none }

        let nearby = response.mapItems
            .compactMap { item -> (String, CLLocationDistance)? in
                guard let name = item.name else { return nil }
                let coordinate = item.placemark.coordinate
                let distance = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                    .distance(from: location)
                return distance <= 3000 ? (name, distance) : nil
            }
            .filter { !$0.0.contains("연습장") && !$0.0.contains("스크린") && !$0.0.contains("파크골프") }
            .sorted { $0.1 < $1.1 }

        for (name, _) in nearby {
            if let club = CourseCatalog.shared.club(matchingName: name) { return .known(club) }
        }
        if let first = nearby.first { return .unknown(name: first.0) }
        return .none
    }

    /// 위치 한 번 받기 (최대 10초 대기)
    func currentLocation() async -> CLLocation? {
        switch manager.authorizationStatus {
        case .denied, .restricted:
            return nil
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        default:
            break
        }
        if let lastLocation, lastLocation.timestamp.timeIntervalSinceNow > -60 { return lastLocation }

        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
            if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
                manager.requestLocation()
            }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                self?.finish(with: nil)
            }
        }
    }

    private func finish(with location: CLLocation?) {
        if let location { lastLocation = location }
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume(returning: location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let location = locations.last
        Task { @MainActor in self.finish(with: location) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(with: nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                if !self.waiters.isEmpty { self.manager.requestLocation() }
            case .denied, .restricted:
                self.finish(with: nil)
            default:
                break
            }
        }
    }
}
