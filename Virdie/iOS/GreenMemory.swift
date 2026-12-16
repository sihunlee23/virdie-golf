//
//  GreenMemory.swift
//  Virdie iOS 앱 타깃 — 그린 위치 학습
//
//  그린 위치를 정하는 순서
//  1) 직접 지정한 위치 (라운드 전 '그린 위치 설정' 지도, 라운드 중 홀 지도에서 지정) — GreenPins
//  2) 학습한 위치: 라운드 중 첫 퍼트를 누른 위치(= 그린 위 한 지점)들의 평균
//     여러 번 칠수록 여러 지점의 평균이 되어 그린 중앙에 가까워집니다.
//

import Foundation
import SwiftData

enum GreenMemory {
    /// 코스 키: 같은 골프장·같은 9홀 코스·같은 홀을 가리킴
    static func courseKeys(club: GolfClub?, front: Int, back: Int, courseName: String) -> [String] {
        // 내가 저장한 코스는 처음 이름만 입력해 쳤던 라운드와 이어지도록 이름 기준 키를 씀
        if let club, club.isMine == true {
            return nameKeys(club.name)
        }
        if let club, club.nines.indices.contains(front), club.nines.indices.contains(back) {
            let frontName = club.nines[front].name, backName = club.nines[back].name
            return (1...9).map { "\(club.id)/\(frontName)/\($0)" } + (1...9).map { "\(club.id)/\(backName)/\($0)" }
        }
        return nameKeys(courseName)
    }

    /// 이름만 있는 골프장 (이름 없이 시작한 '빠른 라운드'는 학습하지 않음)
    private static func nameKeys(_ courseName: String) -> [String] {
        let name = GolfClub.normalize(courseName)
        guard !name.isEmpty else { return [] }
        return (1...18).map { "name:\(name)/\($0)" }
    }

    /// 새 라운드의 홀마다 코스 키와 그린 위치를 채움 (직접 지정한 위치 → 학습한 위치 순)
    static func prepare(_ round: Round, keys: [String], in context: ModelContext) {
        guard keys.count == round.sortedHoles.count else { return }
        let pins = GreenPins.all()
        let learned = greens(for: Set(keys), excluding: round.id, in: context)
        for (hole, key) in zip(round.sortedHoles, keys) {
            hole.courseKey = key
            if let green = pins[key] ?? learned[key] {
                hole.greenLat = green.lat
                hole.greenLon = green.lon
            }
        }
    }

    /// 키별 그린 위치 = 지난 라운드들의 첫 퍼트 위치 평균 (최근 10개, 동떨어진 값 제외)
    static func greens(for keys: Set<String>, excluding roundID: UUID, in context: ModelContext) -> [String: GeoPoint] {
        let descriptor = FetchDescriptor<HoleScore>(predicate: #Predicate { $0.puttLat != nil })
        guard let samples = try? context.fetch(descriptor) else { return [:] }

        var byKey: [String: [GeoPoint]] = [:]
        for hole in samples {
            guard let key = hole.courseKey, keys.contains(key), hole.round?.id != roundID,
                  let lat = hole.puttLat, let lon = hole.puttLon else { continue }
            byKey[key, default: []].append(GeoPoint(lat: lat, lon: lon, time: hole.updatedAt))
        }

        return byKey.compactMapValues { points in
            let recent = points.sorted { ($0.time ?? .distantPast) > ($1.time ?? .distantPast) }.prefix(10)
            let first = average(Array(recent))
            // 평균에서 50m 넘게 떨어진 값(잘못 누른 경우)은 빼고 다시 평균
            let close = recent.filter { $0.distance(to: first) <= 50 }
            return close.isEmpty ? first : average(close)
        }
    }

    private static func average(_ points: [GeoPoint]) -> GeoPoint {
        let n = Double(points.count)
        return GeoPoint(lat: points.reduce(0) { $0 + $1.lat } / n,
                        lon: points.reduce(0) { $0 + $1.lon } / n)
    }
}

/// 직접 지정한 그린 위치 (코스 키 → 위치). 이 기기의 Documents/green-pins.json 에 저장
enum GreenPins {
    private static var url: URL { URL.documentsDirectory.appending(path: "green-pins.json") }
    private static var cache: [String: GeoPoint]?

    static func all() -> [String: GeoPoint] {
        if let cache { return cache }
        let loaded = (try? Data(contentsOf: url))
            .flatMap { try? JSONDecoder().decode([String: GeoPoint].self, from: $0) } ?? [:]
        cache = loaded
        return loaded
    }

    /// nil 이면 지움
    static func set(_ point: GeoPoint?, for key: String) {
        var map = all()
        map[key] = point.map { GeoPoint(lat: $0.lat, lon: $0.lon) }
        cache = map
        if let data = try? JSONEncoder().encode(map) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// 이 키들 중 지정된 개수
    static func count(in keys: [String]) -> Int {
        let map = all()
        return Set(keys).filter { map[$0] != nil }.count
    }
}
