//
//  SharedStore.swift
//  Virdie — Shared (iOS 앱, 위젯, watchOS 앱 공통)
//
//  앱과 위젯 익스텐션이 같은 SwiftData 저장소를 쓰도록 App Group 컨테이너를 사용합니다.
//  ⚠️ appGroupID를 Xcode의 Signing & Capabilities > App Groups에 등록한 값으로 바꾸세요.
//  (워치는 아이폰과 저장소를 공유하지 않습니다. 워치 앱 + 워치 위젯끼리만 공유되고,
//   아이폰과는 WatchSync로 주고받습니다.)
//

import Foundation
import SwiftData
#if DEBUG && os(iOS)
import CoreData
#endif

enum SharedStore {
    static let appGroupID = "group.com.sihunlee.virdie"

    /// 지금 쓰는 데이터 구조 (버전 관리: VirdieSchemaV1 / VirdieMigrationPlan 참고)
    static let schema = Schema(versionedSchema: VirdieSchemaV1.self)

    /// iCloud 백업(CloudKit) 컨테이너 — Xcode Signing & Capabilities > iCloud 에 같은 이름으로 등록
    static let cloudKitContainerID = "iCloud.com.sihunlee.virdie"

    /// App Group 폴더 안의 저장소 경로. App Group을 쓸 수 없으면 nil.
    /// (시뮬레이터는 App Group 설정이 없어도 경로를 돌려주므로, SwiftData의 groupContainer 대신
    ///  경로를 직접 지정합니다 — 설정이 없어도 크래시 없이 동작)
    static var appGroupStoreURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appending(path: "Virdie.store")
    }

    /// iCloud 동기화는 아이폰 "앱 본체"에서만 (위젯·워치는 같은 저장소를 읽기만, 동기화하지 않음)
    private static var syncsWithICloud: Bool {
        #if os(iOS)
        return Bundle.main.bundleURL.pathExtension != "appex"
        #else
        return false
        #endif
    }

    /// 저장소를 열지 못해 새로 만든 경우 true — 앱에서 안내 (이전 파일은 지우지 않고 옆에 보관)
    nonisolated(unsafe) private(set) static var didRecoverFromFailure = false
    /// iCloud 동기화로 저장소를 열었으면 true (설정·상태 줄 표시용)
    nonisolated(unsafe) private(set) static var isCloudSyncEnabled = false

    /// 열기 순서: ① iCloud 동기화 ② 기기 저장만 ③ 손상된 파일을 옆으로 치우고 새로 ④ 메모리
    /// → 어떤 경우에도 앱이 켜지자마자 꺼지지 않음 (예전: 실패하면 fatalError로 즉시 종료)
    static let container: ModelContainer = {
        let url = appGroupStoreURL
        if url == nil {
            print("⚠️ App Group(\(appGroupID))이 설정되지 않아 앱 전용 저장소를 사용합니다. 위젯과 데이터가 공유되지 않습니다.")
        }

        func make(cloud: Bool) throws -> ModelContainer {
            let database: ModelConfiguration.CloudKitDatabase = cloud ? .private(cloudKitContainerID) : .none
            let configuration = url.map { ModelConfiguration(schema: schema, url: $0, cloudKitDatabase: database) }
                ?? ModelConfiguration(schema: schema, groupContainer: .none, cloudKitDatabase: database)
            return try ModelContainer(for: schema, migrationPlan: VirdieMigrationPlan.self, configurations: configuration)
        }

        #if DEBUG && os(iOS)
        if syncsWithICloud { initializeCloudKitSchemaOnce() }
        #endif

        if syncsWithICloud {
            do {
                let container = try make(cloud: true)
                isCloudSyncEnabled = true
                return container
            }
            catch { print("⚠️ [저장소] iCloud 동기화로 열지 못해 기기 저장만 사용: \(error)") }
        }
        do { return try make(cloud: false) }
        catch { print("⚠️ [저장소] 열기 실패: \(error)") }

        // 손상·호환 불가: 기존 파일을 "Virdie-broken-날짜.store"로 옮겨 보관하고 새로 시작
        if let url {
            let stamp = Int(Date.now.timeIntervalSince1970)
            let folder = url.deletingLastPathComponent()
            for suffix in ["", "-shm", "-wal"] {
                let from = folder.appending(path: "Virdie.store\(suffix)")
                let to = folder.appending(path: "Virdie-broken-\(stamp).store\(suffix)")
                try? FileManager.default.moveItem(at: from, to: to)
            }
            didRecoverFromFailure = true
            if syncsWithICloud, let fresh = try? make(cloud: true) {
                isCloudSyncEnabled = true
                return fresh
            }
            if let fresh = try? make(cloud: false) { return fresh }
        }
        // 최후: 메모리 저장소 (이번 실행 동안만) — 그래도 앱은 열림
        didRecoverFromFailure = true
        let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try! ModelContainer(for: schema, configurations: memory)
    }()

    #if DEBUG && os(iOS)
    /// [개발용, Xcode 실행 시에만] iCloud(개발 환경)에 모든 레코드 종류·필드를 한 번에 등록
    /// - 실제 데이터에 값이 없던 필드·종류(예: 동반자)도 빠짐없이 만들어짐
    /// - 그다음 CloudKit Console에서 "Deploy Schema Changes"로 Production(TestFlight·App Store)에 배포
    /// - 실제 기록과 섞이지 않도록 임시 저장소로 실행, 버전마다 한 번만 (모델을 바꾸면 키의 v 숫자를 올리기)
    private static func initializeCloudKitSchemaOnce() {
        let flag = "virdie.cloudKitSchemaInitialized.v1"
        guard !UserDefaults.standard.bool(forKey: flag),
              let model = NSManagedObjectModel.makeManagedObjectModel(for: [Round.self, HoleScore.self, Companion.self])
        else { return }

        let url = FileManager.default.temporaryDirectory.appending(path: "ckschema-init.store")
        let description = NSPersistentStoreDescription(url: url)
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: cloudKitContainerID)
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        description.shouldAddStoreAsynchronously = false

        let container = NSPersistentCloudKitContainer(name: "VirdieSchemaInit", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError {
            print("⚠️ [iCloud 스키마] 임시 저장소를 열지 못함: \(loadError)")
            return
        }
        do {
            try container.initializeCloudKitSchema()
            UserDefaults.standard.set(true, forKey: flag)
            print("✅ [iCloud 스키마] 개발 환경에 전체 구조 등록 완료 → CloudKit Console에서 Production으로 배포하세요")
        } catch {
            print("⚠️ [iCloud 스키마] 등록 실패 (iCloud 로그인·네트워크 확인): \(error)")
        }
        for store in container.persistentStoreCoordinator.persistentStores {
            try? container.persistentStoreCoordinator.remove(store)
        }
        for suffix in ["", "-shm", "-wal"] {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: url.path + suffix))
        }
    }
    #endif

    /// SwiftUI 프리뷰용 메모리 저장소
    @MainActor
    static let preview: ModelContainer = {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try! ModelContainer(for: schema, configurations: configuration)
        let round = CourseTemplate.quickRound(name: "프리뷰 CC")
        for (i, hole) in round.sortedHoles.prefix(6).enumerated() {
            hole.strokes = hole.par + [0, 1, -1, 2, 0, 1][i]
            hole.putts = 2
        }
        round.currentHoleIndex = 6
        round.myName = "나"
        for (name, offsets) in [("민수", [1, 0, 1, 2, 0, 1]), ("지영", [0, -1, 0, 1, 1, 0])] {
            let companion = round.addCompanion(named: name)
            for (i, hole) in round.sortedHoles.prefix(6).enumerated() {
                companion.setStrokes(hole.par + offsets[i], at: i)
            }
        }
        container.mainContext.insert(round)
        return container
    }()
}

enum RoundRepository {
    static func activeRound(in context: ModelContext) throws -> Round? {
        var descriptor = FetchDescriptor<Round>(
            predicate: #Predicate { !$0.isFinished && !$0.isPaused },
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    static func round(id: UUID, in context: ModelContext) throws -> Round? {
        var descriptor = FetchDescriptor<Round>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    /// 진행 중인 라운드를 모두 중간 저장 상태로 (다른 라운드를 이어하기 전에 사용)
    static func pauseActiveRounds(in context: ModelContext, except keep: Round? = nil) throws {
        let rounds = try context.fetch(FetchDescriptor<Round>(predicate: #Predicate { !$0.isFinished && !$0.isPaused }))
        for round in rounds where round !== keep { round.pause() }
    }

    /// 새 라운드를 시작하면 기존 진행 중 라운드는 종료 처리
    @discardableResult
    static func startQuickRound(in context: ModelContext, name: String = "빠른 라운드",
                                courseHandicap: Int = 0, format: ScoringFormat = .stroke,
                                pars: [Int]? = nil, strokeIndexes: [Int]? = nil,
                                distances: [Int?]? = nil) throws -> Round {
        if let active = try activeRound(in: context) { active.finish() }
        let round = CourseTemplate.quickRound(name: name, courseHandicap: courseHandicap,
                                              format: format, pars: pars,
                                              strokeIndexes: strokeIndexes, distances: distances)
        context.insert(round)
        try context.save()
        return round
    }
}

// MARK: - 동기화용 전송 형식 (아이폰 ↔ 워치)

struct HolePayload: Codable, Sendable {
    var number: Int
    var par: Int
    var strokeIndex: Int
    var distance: Int?
    var strokes: Int
    var putts: Int
    var penalties: Int
    var fairwayRaw: String?
    var updatedAt: Date
    // 위치 정보 (이전 버전과 호환되도록 모두 옵셔널)
    var shots: [GeoPoint]?
    var greenLat: Double?
    var greenLon: Double?
    var puttLat: Double?
    var puttLon: Double?
    var courseKey: String?
}

struct RoundPayload: Codable, Sendable {
    var id: UUID
    var date: Date
    var courseName: String
    var courseHandicap: Int
    var courseRating: Double?
    var slopeRating: Int?
    var formatRaw: String
    var currentHoleIndex: Int
    var isFinished: Bool
    var isPaused: Bool?   // 이전 버전과 호환되도록 옵셔널
    var updatedAt: Date
    var holes: [HolePayload]

    init(_ round: Round) {
        id = round.id
        date = round.date
        courseName = round.courseName
        courseHandicap = round.courseHandicap
        courseRating = round.courseRating
        slopeRating = round.slopeRating
        formatRaw = round.formatRaw
        currentHoleIndex = round.currentHoleIndex
        isFinished = round.isFinished
        isPaused = round.isPaused
        updatedAt = round.updatedAt
        holes = round.sortedHoles.map {
            HolePayload(number: $0.number, par: $0.par, strokeIndex: $0.strokeIndex,
                        distance: $0.distance, strokes: $0.strokes, putts: $0.putts, penalties: $0.penalties,
                        fairwayRaw: $0.fairwayRaw, updatedAt: $0.updatedAt,
                        shots: $0.shots, greenLat: $0.greenLat, greenLon: $0.greenLon,
                        puttLat: $0.puttLat, puttLon: $0.puttLon, courseKey: $0.courseKey)
        }
    }

    /// 받은 데이터를 로컬 저장소에 병합합니다. 홀마다 더 최근에 바뀐 쪽을 채택합니다.
    func merge(into context: ModelContext) throws {
        let round: Round
        if let existing = try RoundRepository.round(id: id, in: context) {
            round = existing
        } else {
            round = Round(id: id, courseName: courseName,
                          pars: holes.map(\.par), strokeIndexes: holes.map(\.strokeIndex),
                          distances: holes.map(\.distance),
                          courseHandicap: courseHandicap, courseRating: courseRating,
                          slopeRating: slopeRating)
            round.date = date
            round.updatedAt = .distantPast
            context.insert(round)
        }

        if updatedAt > round.updatedAt {
            round.courseName = courseName
            round.courseHandicap = courseHandicap
            round.formatRaw = formatRaw
            round.currentHoleIndex = currentHoleIndex
            round.isFinished = isFinished
            round.isPaused = isPaused ?? false
            round.date = date
            round.courseRating = courseRating
            round.slopeRating = slopeRating
            round.updatedAt = updatedAt
        }

        let localHoles = Dictionary(round.sortedHoles.map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
        for remote in holes {
            guard let local = localHoles[remote.number] else { continue }
            // 코스 정보(그린 위치·코스 키)는 시각과 관계없이 비어 있으면 채움
            if local.courseKey == nil, let key = remote.courseKey { local.courseKey = key }
            if local.greenLat == nil, let lat = remote.greenLat, let lon = remote.greenLon {
                local.greenLat = lat
                local.greenLon = lon
            }
            guard remote.updatedAt > local.updatedAt else { continue }
            local.shots = remote.shots ?? []
            local.puttLat = remote.puttLat
            local.puttLon = remote.puttLon
            local.par = remote.par
            local.strokeIndex = remote.strokeIndex
            local.distance = remote.distance
            local.strokes = remote.strokes
            local.putts = remote.putts
            local.penalties = remote.penalties
            local.fairwayRaw = remote.fairwayRaw
            local.updatedAt = remote.updatedAt
        }
        try context.save()
    }
}
