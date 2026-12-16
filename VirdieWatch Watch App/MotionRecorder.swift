//
//  MotionRecorder.swift
//  Virdie Watch App 타깃 — 오토 샷 트래킹
//
//  1) 스윙 데이터 수집 모드
//     라운드 중 손목 움직임(모션 센서)을 초당 50번 기록하고,
//     + / 퍼트 / 벌타 / 다음 홀 을 누른 시각을 "정답 표시(이벤트)"로 함께 저장합니다.
//     라운드가 끝나면 파일을 아이폰으로 보내고, 아이폰에서 묶어서 공유할 수 있습니다.
//  2) 스윙·퍼트 감지 제안 모드 (2단계)
//     같은 센서 값으로 실시간 감지 → 진동 + "+1타?" / "+1 퍼트?" 를 띄움. 탭하면 기록.
//     스윙 기준 v2(12/4 실내 빈 스윙 + 12/7 실제 라운드): 회전 10 rad/s 이상 + 그 순간(±0.3초) 가속도 3g 이상
//       · 풀스윙 제안은 피니시 후(약 3초 뒤, 앞뒤 걷기 리듬 확인 후)에 띄움 — 걸으며 팔 흔들기 오탐 방지
//       · 그린까지 30m 이내면 제안 안 함 (퍼트·연습 스트로크 오탐 방지)
//     퍼트 기준 v2(2026-12 실내 퍼트 9회 + 연습 퍼트 분석): 팔을 늘어뜨린 채(중력이 워치 x축 방향)
//       손목 y축으로 백스트로크 → 그보다 빠른 포워드 스트로크 (각 0.1~0.9초, 포워드 2.5~8 rad/s, 가속도 4g 미만)
//       · 왼손 착용이면 백스트로크가 + 방향 (오른손은 반대)
//       · 그 홀에 이미 1타 이상일 때만. 그린이 60m 넘게 멀다고 '확실할 때'(GPS 정확·최신)만 제외
//         → GPS가 약하거나 그린 위치를 몰라도 제안함
//     공통: 직전 12초 안에 직접 + / 퍼트 + 를 눌렀으면 제안 안 함 (이미 기록된 샷)
//           제안 / 수락 / 거절 / 시간 초과도 이벤트로 기록 → 기준값을 다듬는 데 사용
//
//  파일 (라운드마다 폴더 하나, 수집 모드가 켜진 경우)
//  - meta.json    : 기록 형식, 시작 시각, 워치 착용 손, 골프장
//  - motion.bin   : [Float32 시각(초, 시작 기준)] + [Int16 × 9] 반복 (22바이트/샘플)
//                   사용자 가속도 xyz(g×1000), 회전 속도 xyz(rad/s×500), 중력 xyz(×10000)
//  - events.jsonl : 한 줄에 이벤트 하나 {"t":초, "type":"stroke+", "hole":3, ...}
//

import CoreMotion
import Foundation
import Observation
import WatchConnectivity
import WatchKit

/// 감지한 동작 종류
enum SwingKind: String, Sendable {
    case full   // 일반 샷 (드라이버·아이언·어프로치)
    case putt
}

/// 화면에 띄울 감지 제안
struct SwingSuggestion: Identifiable, Equatable {
    let id = UUID()
    let date = Date.now
    let kind: SwingKind
    let hole: Int
    let strokesBefore: Int
}

@MainActor
@Observable
final class MotionRecorder {
    static let shared = MotionRecorder()

    static let rateHz: Double = 50
    private static let enabledKey = "virdie.collectSwingData"
    private static let suggestKey = "virdie.swingSuggest"

    /// 제안을 띄우지 않는 조건
    static let coveredSeconds: TimeInterval = 12     // 직전에 + 를 눌렀으면 이미 기록된 샷
    static let greenSkipMeters = 30                  // 그린 근처 (일반 샷 제안 안 함)
    static let puttFarMeters = 60                    // GPS가 확실한데 그린이 이보다 멀면 퍼트 제안 안 함
    static let suggestionTimeout: TimeInterval = 8   // 제안이 떠 있는 시간

    // MARK: 설정

    private var enabledStorage: Bool = UserDefaults.standard.object(forKey: "virdie.collectSwingData") as? Bool ?? true
    /// 설정: 데이터 수집 켜기/끄기 (개발 단계라 기본 켜짐)
    var isEnabled: Bool {
        get { enabledStorage }
        set {
            enabledStorage = newValue
            UserDefaults.standard.set(newValue, forKey: Self.enabledKey)
        }
    }

    private var suggestStorage: Bool = UserDefaults.standard.object(forKey: "virdie.swingSuggest") as? Bool ?? true
    /// 설정: 스윙 감지 제안 켜기/끄기 (기본 켜짐)
    var isSuggestEnabled: Bool {
        get { suggestStorage }
        set {
            suggestStorage = newValue
            UserDefaults.standard.set(newValue, forKey: Self.suggestKey)
        }
    }

    // MARK: 상태

    /// 센서를 읽는 중 (수집 또는 제안 중 하나라도 켜져 있으면)
    private(set) var isSensing = false
    /// 파일로 기록 중 (수집 모드)
    private(set) var isRecording = false
    private(set) var eventCount = 0
    /// 아직 아이폰으로 못 보낸 파일 수 (워치에 남아 있는 파일)
    private(set) var pendingFiles = 0
    /// 지금 화면에 떠 있는 제안
    private(set) var suggestion: SwingSuggestion?
    /// 이번 라운드에서 감지한 스윙 수 (화면 표시용)
    private(set) var detectedCount = 0

    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "virdie.motion"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()
    @ObservationIgnored private var writer: MotionFileWriter?
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var startUptime: TimeInterval = 0
    @ObservationIgnored private weak var round: Round?
    @ObservationIgnored private var lastManualStroke: Date?

    static var rootFolder: URL {
        URL.documentsDirectory.appending(path: "SwingData", directoryHint: .isDirectory)
    }

    // MARK: 시작 / 종료

    func start(round: Round) {
        guard !isSensing, isEnabled || isSuggestEnabled, motion.isDeviceMotionAvailable else { return }
        self.round = round
        startUptime = ProcessInfo.processInfo.systemUptime
        eventCount = 0
        detectedCount = 0
        suggestion = nil

        // 수집 모드: 파일 준비
        var writer: MotionFileWriter?
        if isEnabled {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let stamp = formatter.string(from: .now)
            let folder = Self.rootFolder.appending(path: "\(stamp)_\(round.id.uuidString.prefix(8))",
                                                   directoryHint: .isDirectory)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                writer = try MotionFileWriter(url: folder.appending(path: "motion.bin"))
                self.folder = folder
                try writeMeta(round: round, to: folder)
                isRecording = true
            } catch {
                print("⚠️ [스윙 데이터] 파일 준비 실패: \(error)")
                writer = nil
                self.folder = nil
            }
        }
        self.writer = writer

        let detector = isSuggestEnabled ? SwingDetector() : nil
        // 착용 손에 따라 백스트로크 회전 방향이 반대 (왼손 +, 오른손 −)
        let backSign: Double = WKInterfaceDevice.current().wristLocation == .left ? 1 : -1
        let puttDetector = isSuggestEnabled ? PuttDetector(backSign: backSign) : nil
        motion.deviceMotionUpdateInterval = 1 / Self.rateHz
        motion.startDeviceMotionUpdates(to: queue,
                                        withHandler: Self.handler(writer: writer, detector: detector,
                                                                  puttDetector: puttDetector, start: startUptime))
        isSensing = true
        mark("start", hole: round.currentHole?.number,
             extra: ["collect": isRecording, "suggest": detector != nil])
        print("[오토 샷] 센서 시작 — 수집 \(isRecording ? "켬" : "끔"), 제안 \(detector != nil ? "켬" : "끔")")
    }

    /// 라운드를 마치거나 중간 저장할 때 → 센서 종료, 기록 파일은 아이폰으로 전송
    func stop() {
        guard isSensing else { return }
        mark("stop", hole: nil, extra: ["detected": detectedCount])
        motion.stopDeviceMotionUpdates()
        let writer = self.writer
        queue.addOperation { writer?.close() }
        queue.waitUntilAllOperationsAreFinished()
        isSensing = false
        isRecording = false
        suggestion = nil
        self.writer = nil
        let finished = folder
        folder = nil
        round = nil
        if let finished {
            print("[스윙 데이터] 기록 종료, 아이폰으로 전송: \(finished.lastPathComponent)")
            sendPending()
        }
    }

    // MARK: 스윙 감지 → 제안

    /// 모션 큐에서 스윙·퍼트를 감지하면 메인으로 넘어와 호출됨
    private func detected(_ kind: SwingKind, info: [String: Any]) {
        guard isSensing, let round, let hole = round.currentHole else { return }
        detectedCount += 1
        let type = kind == .putt ? "putt-like" : "swing"
        let greenMeters = ShotLocator.shared.lastKnownDistance(to: hole.greenPoint)
        func log(_ result: String) {
            var extra = info
            extra["result"] = result
            if let greenMeters { extra["greenM"] = greenMeters }
            mark(type, hole: hole.number, extra: extra)
        }

        // 이미 + 를 누른 샷이면 제안하지 않음 (기록만)
        if let last = lastManualStroke, Date.now.timeIntervalSince(last) < Self.coveredSeconds {
            log("covered")
            return
        }
        // GPS 위치가 정확하고 최신일 때만 '그린과의 거리'를 판단 근거로 씀
        let confident = ShotLocator.shared.hasGoodFix(maxAge: 30, accuracy: 20)
        switch kind {
        case .full:
            // 그린 근처면 일반 샷은 제안하지 않음
            if confident, let greenMeters, greenMeters <= Self.greenSkipMeters {
                log("green")
                return
            }
        case .putt:
            // 퍼트는 첫 샷이 될 수 없음
            if hole.strokes == 0 {
                log("no-stroke")
                return
            }
            // 그린에서 확실히 먼 경우만 제외 (GPS가 약하거나 그린 위치를 모르면 제안)
            if confident, let greenMeters, greenMeters > Self.puttFarMeters {
                log("far")
                return
            }
        }
        // 이미 제안이 떠 있으면 새로 띄우지 않음
        guard suggestion == nil else {
            log("busy")
            return
        }

        log("suggested")
        // 풀스윙은 걷기 확인 때문에 이미 스윙 3초 뒤에 도착 → 바로 표시
        let delay: Double = kind == .putt ? 0.8 : 0.1
        let holeNumber = hole.number
        Task { [weak self] in
            // 스윙 도중에 진동이 울리지 않도록 피니시가 끝난 뒤에 띄움
            try? await Task.sleep(for: .seconds(delay))
            guard let self, self.isSensing, self.suggestion == nil,
                  let current = self.round?.currentHole, current.number == holeNumber else { return }
            // 그 사이 직접 + 를 눌렀으면 띄우지 않음
            if let last = self.lastManualStroke, Date.now.timeIntervalSince(last) < 3 { return }
            let newSuggestion = SwingSuggestion(kind: kind, hole: holeNumber, strokesBefore: current.strokes)
            self.suggestion = newSuggestion
            WKInterfaceDevice.current().play(.notification)

            let id = newSuggestion.id
            try? await Task.sleep(for: .seconds(Self.suggestionTimeout))
            guard self.suggestion?.id == id else { return }
            self.suggestion = nil
            self.mark("suggest-timeout", hole: holeNumber)
        }
    }

    /// "+1타" 를 눌렀을 때
    func acceptSuggestion() {
        guard let current = suggestion, let round, let hole = round.currentHole else {
            suggestion = nil
            return
        }
        suggestion = nil
        let elapsed = Date.now.timeIntervalSince(current.date)
        mark("suggest-accept", hole: hole.number,
             extra: ["after": (elapsed * 10).rounded() / 10, "kind": current.kind.rawValue])

        let before = hole.strokes
        if current.kind == .putt {
            round.recordPutt(1)
        } else {
            round.adjustCurrentHole(by: 1)
        }
        hole.updatedAt = .now
        if hole.strokes == before + 1 {
            let isPutt = current.kind == .putt
            mark(isPutt ? "putt+" : "stroke+", hole: hole.number, source: "suggest")
            ShotLocator.shared.stamp { point in
                hole.addShot(point, isPutt: isPutt)
                WatchSync.shared.send(round)
            }
        }
        WatchSync.shared.send(round)
    }

    /// "아니요" 를 눌렀을 때
    func dismissSuggestion() {
        guard let current = suggestion else { return }
        suggestion = nil
        mark("suggest-dismiss", hole: current.hole)
    }

    // MARK: 아이폰으로 보내기

    /// 워치에 남아 있는 모든 라운드 폴더를 아이폰으로 보냄 (이미 보내는 중인 파일은 건너뜀)
    /// - 라운드 종료 시, 워치 앱이 켜질 때(연결 활성화), "아이폰으로 보내기" 버튼에서 호출
    /// - 앱이 꺼져 있는 동안 라운드가 끝나서 stop()이 불리지 못한 경우도 여기서 복구됨
    func sendPending() {
        let fm = FileManager.default
        let session = WCSession.default
        let canSend = WCSession.isSupported() && session.activationState == .activated
        let sending = Set(canSend ? session.outstandingFileTransfers.map { $0.file.fileURL.standardizedFileURL.path() } : [])
        let folders = (try? fm.contentsOfDirectory(at: Self.rootFolder, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        var remaining = 0
        for dir in folders {
            guard (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            if isRecording, dir.standardizedFileURL == folder?.standardizedFileURL { continue }   // 기록 중인 폴더는 제외
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            if files.isEmpty {                       // 다 보낸 폴더는 정리
                try? fm.removeItem(at: dir)
                continue
            }
            remaining += files.count
            guard canSend else { continue }
            for file in files where !sending.contains(file.standardizedFileURL.path()) {
                session.transferFile(file, metadata: ["swingSession": dir.lastPathComponent])
            }
        }
        pendingFiles = remaining
        print("[스윙 데이터] 보낼 파일 \(remaining)개 (연결: \(canSend ? "됨" : "안 됨"))")
    }

    /// 파일 하나 전송이 끝났을 때 (WatchSync에서 호출) — 남은 수 갱신, 빈 폴더 정리
    func transferFinished(_ fileURL: URL, errorMessage: String?) {
        if let errorMessage {
            print("⚠️ [스윙 데이터] 전송 실패: \(fileURL.lastPathComponent) — \(errorMessage)")
        } else {
            try? FileManager.default.removeItem(at: fileURL)
        }
        let fm = FileManager.default
        let folders = (try? fm.contentsOfDirectory(at: Self.rootFolder, includingPropertiesForKeys: nil)) ?? []
        var remaining = 0
        for dir in folders {
            if isRecording, dir.standardizedFileURL == folder?.standardizedFileURL { continue }
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            if files.isEmpty { try? fm.removeItem(at: dir) }
            remaining += files.count
        }
        pendingFiles = remaining
    }

    // MARK: 이벤트 (정답 표시)

    /// 버튼을 누른 순간 기록. type 예: "stroke+", "stroke-", "putt+", "putt-", "penalty+", "next",
    /// "swing"(감지), "suggest-accept", "suggest-dismiss", "suggest-timeout"
    func mark(_ type: String, hole: Int?, source: String? = nil, extra: [String: Any] = [:]) {
        // 타수가 늘어난 순간 기억 → 직후 감지된 스윙은 "이미 기록됨"
        if (type == "stroke+" || type == "putt+" || type == "penalty+") && source != "suggest" {
            lastManualStroke = .now
            // 제안이 떠 있는 동안 직접 + 를 눌렀다면 → 제안이 맞았다는 뜻
            if source != "suggest", let current = suggestion {
                suggestion = nil
                writeEvent(["type": "suggest-manual", "hole": current.hole])
            }
        }
        // + 를 누르고 바로 − 로 취소했다면 → 그 뒤 스윙은 아직 기록 안 된 샷
        if type == "stroke-" || type == "putt-" { lastManualStroke = nil }
        var event: [String: Any] = ["type": type]
        if let hole { event["hole"] = hole }
        if let source { event["source"] = source }
        event.merge(extra) { a, _ in a }
        writeEvent(event)
    }

    /// 걷기 필터가 스윙 후보를 버렸을 때 기록 (기준 조정용)
    func noteWalkRejected(rot: Double, acc: Double) {
        writeEvent(["type": "walk-rejected", "rot": (rot * 10).rounded() / 10, "acc": (acc * 100).rounded() / 100])
    }

    private func writeEvent(_ fields: [String: Any]) {
        guard isRecording, let folder else { return }
        var event = fields
        event["t"] = ProcessInfo.processInfo.systemUptime - startUptime
        event["date"] = Date.now.timeIntervalSince1970
        if let point = ShotLocator.shared.currentPoint {
            event["lat"] = point.lat
            event["lon"] = point.lon
        }
        // GPS 상태 (정확도 m, 몇 초 전 위치인지) — 위치 문제 분석용
        if let fix = ShotLocator.shared.latest {
            event["gpsAcc"] = Int(fix.horizontalAccuracy.rounded())
            event["gpsAge"] = Int(-fix.timestamp.timeIntervalSinceNow)
        }
        guard var line = try? JSONSerialization.data(withJSONObject: event, options: [.sortedKeys]) else { return }
        line.append(0x0A)
        let url = folder.appending(path: "events.jsonl")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(line)
            try? handle.close()
        } else {
            try? line.write(to: url)
        }
        eventCount += 1
    }

    // MARK: 내부

    /// 모션 큐(백그라운드)에서 불리는 처리기 — 메인 스레드 전용으로 묶이지 않도록 nonisolated로 만듦
    nonisolated private static func handler(writer: MotionFileWriter?, detector: SwingDetector?,
                                            puttDetector: PuttDetector?,
                                            start: TimeInterval) -> CMDeviceMotionHandler {
        { data, _ in
            guard let data else { return }
            writer?.append(data, since: start)
            let r = data.rotationRate, a = data.userAcceleration
            let rot = (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot()
            let acc = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            // 위아래(중력 방향) 가속도 — 걸을 때 발걸음 충격을 찾는 데 사용
            let g = data.gravity
            let gNorm = max((g.x * g.x + g.y * g.y + g.z * g.z).squareRoot(), 0.0001)
            let vert = -(a.x * g.x + a.y * g.y + a.z * g.z) / gNorm
            if let hit = detector?.process(t: data.timestamp, rot: rot, acc: acc, vert: vert) {
                let info: [String: Any] = ["rot": (hit.rot * 10).rounded() / 10, "acc": (hit.acc * 100).rounded() / 100]
                let sendable = SendableInfo(info)
                Task { @MainActor in MotionRecorder.shared.detected(.full, info: sendable.value) }
            }
            if let walk = detector?.takeRejectedWalk() {
                Task { @MainActor in MotionRecorder.shared.noteWalkRejected(rot: walk.rot, acc: walk.acc) }
            }
            if let hit = puttDetector?.process(t: data.timestamp, ry: r.y, rot: rot, acc: acc,
                                               gravityX: data.gravity.x) {
                let info: [String: Any] = ["back": (hit.back * 10).rounded() / 10,
                                           "thru": (hit.through * 10).rounded() / 10,
                                           "acc": (hit.acc * 100).rounded() / 100]
                let sendable = SendableInfo(info)
                Task { @MainActor in MotionRecorder.shared.detected(.putt, info: sendable.value) }
            }
        }
    }

    private func writeMeta(round: Round, to folder: URL) throws {
        let device = WKInterfaceDevice.current()
        let meta: [String: Any] = [
            "version": 1,
            "rateHz": Self.rateHz,
            "startDate": Date.now.timeIntervalSince1970,
            "roundID": round.id.uuidString,
            "course": round.courseName,
            "pars": round.pars,
            "wrist": device.wristLocation == .left ? "left" : "right",
            "crown": device.crownOrientation == .left ? "left" : "right",
            "watchModel": device.model,
            "watchOS": device.systemVersion,
            "suggest": isSuggestEnabled,
            "detector": ["rot": SwingDetector.rotThreshold, "acc": SwingDetector.accThreshold,
                         "window": SwingDetector.accWindow, "refractory": SwingDetector.refractory,
                         "puttVersion": 2, "swingVersion": 3],
            "sampleFormat": "little-endian; Float32 t(s since start) + Int16[9]: userAccel xyz (g*1000), rotationRate xyz (rad/s*500), gravity xyz (*10000)",
            "bytesPerSample": 22,
        ]
        let data = try JSONSerialization.data(withJSONObject: meta, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: folder.appending(path: "meta.json"))
    }
}

/// 이벤트 기록용 값 묶음을 모션 큐 → 메인으로 넘기기 위한 포장 (숫자·문자열만 담음)
nonisolated struct SendableInfo: @unchecked Sendable {
    let value: [String: Any]
    init(_ value: [String: Any]) { self.value = value }
}

/// 실시간 퍼트 감지 (모션 큐에서만 사용)
/// 손목 y축 회전이 한쪽(백스트로크) → 반대쪽(포워드 스트로크)으로 이어지는 진자 운동을 찾음
nonisolated final class PuttDetector: @unchecked Sendable {
    static let lobeThreshold = 0.6      // rad/s — 이보다 빠르면 '움직이는 중'
    static let maxGap = 0.25            // 초 — 백스트로크 끝 ~ 포워드 시작 사이
    static let backDuration = 0.15...0.9
    static let throughDuration = 0.12...0.7
    static let peakRange = 1.3...8.0    // rad/s
    static let minThroughPeak = 2.5     // rad/s — 포워드 스트로크가 이보다 느리면 잔동작
    static let throughRatio = 1.2       // 포워드가 백스트로크보다 이만큼 빨라야 함
    static let maxRotation = 9.0        // rad/s — 이보다 빠르면 일반 스윙
    static let maxAcceleration = 4.0    // g
    static let minGravityX = 0.55       // 팔을 늘어뜨린 자세
    static let maxRecentLobes = 5       // 직전 3초에 '팔을 늘어뜨린 채' 흔들림이 이보다 많으면 걷기
    static let walkGravityX = 0.6       // 걷기 판단에 세는 흔들림: 팔을 늘어뜨린 상태의 것만 (버튼 누르는 동작 제외)

    /// 백스트로크 방향 (왼손 착용 +1, 오른손 −1)
    private let backSign: Double
    init(backSign: Double = 1) { self.backSign = backSign }
    static let refractory = 3.0

    private struct Lobe {
        var sign: Double
        var start: Double
        var end: Double
        var peak: Double
        var maxRot: Double
        var maxAcc: Double
        var gravityX: Double
    }

    private var current: Lobe?
    private var lobes: [Lobe] = []
    private var lastDetection = -1_000.0

    func process(t: Double, ry: Double, rot: Double, acc: Double,
                 gravityX: Double) -> (back: Double, through: Double, acc: Double)? {
        let sign: Double = ry >= Self.lobeThreshold ? 1 : (ry <= -Self.lobeThreshold ? -1 : 0)
        var result: (back: Double, through: Double, acc: Double)?

        if var lobe = current, sign != lobe.sign {
            lobe.end = t
            current = nil
            lobes.append(lobe)
            if lobes.count > 12 { lobes.removeFirst(lobes.count - 12) }
            result = evaluate()
        }
        if sign != 0 {
            if var lobe = current {
                lobe.peak = max(lobe.peak, abs(ry))
                lobe.maxRot = max(lobe.maxRot, rot)
                lobe.maxAcc = max(lobe.maxAcc, acc)
                current = lobe
            } else {
                current = Lobe(sign: sign, start: t, end: t, peak: abs(ry), maxRot: rot, maxAcc: acc,
                               gravityX: abs(gravityX))
            }
        }
        return result
    }

    private func evaluate() -> (back: Double, through: Double, acc: Double)? {
        guard lobes.count >= 2 else { return nil }
        let back = lobes[lobes.count - 2], through = lobes[lobes.count - 1]
        guard back.sign != through.sign,
              through.start - back.end <= Self.maxGap,
              through.end - lastDetection >= Self.refractory,
              Self.backDuration.contains(back.end - back.start),
              Self.throughDuration.contains(through.end - through.start),
              Self.peakRange.contains(max(back.peak, through.peak)),
              through.peak >= back.peak * Self.throughRatio,
              through.peak >= Self.minThroughPeak,
              back.sign == backSign,
              max(back.maxRot, through.maxRot) < Self.maxRotation,
              max(back.maxAcc, through.maxAcc) < Self.maxAcceleration,
              back.gravityX >= Self.minGravityX else { return nil }
        let recent = lobes.dropLast(2)
            .filter { back.start - $0.end < 3.0 && $0.gravityX >= Self.walkGravityX }.count
        guard recent < Self.maxRecentLobes else { return nil }
        lastDetection = through.end
        return (back.peak, through.peak, max(back.maxAcc, through.maxAcc))
    }
}

/// 실시간 스윙 감지 (모션 큐에서만 사용)
/// 회전 속도가 기준을 넘는 순간을 후보로 잡고, 그 앞뒤 0.3초 안에 가속도도 기준을 넘으면 스윙으로 판단
nonisolated final class SwingDetector: @unchecked Sendable {
    static let rotThreshold = 10.0   // rad/s — 일상 동작은 대부분 5 이하, 빈 스윙 13~23, 실제 라운드(12/7) 11~16
    static let accThreshold = 3.0    // g — 손목만 세게 돌리는 동작(가속도 낮음)을 걸러냄
    static let accWindow = 0.3       // 초
    static let refractory = 5.0      // 초 — 스윙 하나를 여러 번 세지 않도록

    // ── 걷기 필터 (12/7 추가) ─────────────────────────────
    // 걸으면서 팔을 세게 흔들면 회전·가속도 기준을 넘을 수 있음.
    // 실제 스윙은 "어드레스(정지) → 스윙 → 피니시"라서, 앞뒤 둘 다 걷는 리듬이 있으면 스윙이 아님.
    //  - 회전 리듬: 5 rad/s 넘는 봉우리가 앞(-3.0~-0.9초) 4개 이상, 뒤(+1.0~+3.0초) 5개 이상
    //    (12/10: 뒤 4→5 — 연습 스윙을 여러 번 하고 친 실제 스윙이 걸러지던 것 수정)
    //  - 발걸음 리듬: 앞·뒤 각각 0.35~0.8초 간격의 위아래 충격(0.15g 이상)이 2번 이상
    // 지금까지 받은 데이터의 스윙 후보 50개 중 걸러지는 건 2개, 수락했던 스윙은 모두 유지
    // ⚠️ 기준을 바꾸면 Tools/swing_report.py 의 SwingDetector도 똑같이 바꾸고 --check 로 확인
    static let walkPre = (-3.0, -0.9)
    static let walkPost = (1.0, 3.0)
    static let walkRotPeak = 5.0
    static let walkRotPeaksBefore = 4
    static let walkRotPeaksAfter = 5
    static let walkStepAcc = 0.15
    static let walkStepsNeeded = 2

    private struct Sample { let t: Double; let rot: Double; let vert: Double }
    private var history: [Sample] = []          // 최근 약 7초
    private var recentAcc: [(t: Double, a: Double)] = []
    private var candidate: (t: Double, rot: Double, acc: Double)?
    private var pending: (t: Double, rot: Double, acc: Double)?   // 기준은 넘었고, 뒤 3초 걷기 여부를 기다리는 중
    private var lastDetection = -1_000.0
    /// 걷기로 판단해 버린 후보 (기록용, 한 번 꺼내면 비워짐)
    private var rejectedWalk: (rot: Double, acc: Double)?
    func takeRejectedWalk() -> (rot: Double, acc: Double)? {
        defer { rejectedWalk = nil }
        return rejectedWalk
    }

    /// 스윙이면 (최대 회전, 최대 가속도) 반환 — 걷기 확인 때문에 스윙 후 약 3초 뒤에 반환됨
    /// - vert: 중력 방향(위아래) 가속도 (g)
    func process(t: Double, rot: Double, acc: Double, vert: Double) -> (rot: Double, acc: Double)? {
        history.append(Sample(t: t, rot: rot, vert: vert))
        while let first = history.first, t - first.t > 7.0 { history.removeFirst() }
        recentAcc.append((t, acc))
        while let first = recentAcc.first, t - first.t > Self.accWindow { recentAcc.removeFirst() }

        // 걷기 확인이 끝날 때까지 기다린 후보
        if let waiting = pending, t - waiting.t >= Self.walkPost.1 {
            pending = nil
            if isWalking(around: waiting.t) {
                rejectedWalk = (waiting.rot, waiting.acc)
                return nil
            }
            return (waiting.rot, waiting.acc)
        }

        if var current = candidate {
            current.rot = max(current.rot, rot)
            current.acc = max(current.acc, acc)
            candidate = current
            guard t - current.t >= Self.accWindow else { return nil }
            candidate = nil
            guard current.acc >= Self.accThreshold else { return nil }
            lastDetection = current.t
            pending = current
            return nil
        }

        if pending == nil, rot >= Self.rotThreshold, t - lastDetection >= Self.refractory {
            candidate = (t, rot, recentAcc.map(\.a).max() ?? acc)
        }
        return nil
    }

    private func isWalking(around peak: Double) -> Bool {
        let before = rhythm(from: peak + Self.walkPre.0, to: peak + Self.walkPre.1)
        let after = rhythm(from: peak + Self.walkPost.0, to: peak + Self.walkPost.1)
        let armSwinging = before.rotPeaks >= Self.walkRotPeaksBefore && after.rotPeaks >= Self.walkRotPeaksAfter
        let stepping = before.steps >= Self.walkStepsNeeded && after.steps >= Self.walkStepsNeeded
        return armSwinging || stepping
    }

    /// 구간 안의 회전 봉우리 수, 규칙적인 발걸음 간격 수
    private func rhythm(from start: Double, to end: Double) -> (rotPeaks: Int, steps: Int) {
        let window = history.filter { $0.t >= start && $0.t < end }
        guard window.count >= 3 else { return (0, 0) }
        var rotPeaks = 0
        var stepTimes: [Double] = []
        for i in 1..<(window.count - 1) {
            let prev = window[i - 1], cur = window[i], next = window[i + 1]
            if cur.rot > Self.walkRotPeak, cur.rot >= prev.rot, cur.rot > next.rot { rotPeaks += 1 }
            if cur.vert > Self.walkStepAcc, cur.vert >= prev.vert, cur.vert > next.vert,
               stepTimes.last.map({ cur.t - $0 > 0.3 }) ?? true {
                stepTimes.append(cur.t)
            }
        }
        var steps = 0
        for (a, b) in zip(stepTimes, stepTimes.dropFirst()) where (0.35...0.8).contains(b - a) { steps += 1 }
        return (rotPeaks, steps)
    }
}

/// 모션 샘플을 버퍼에 모았다가 파일에 이어 씀 (모션 큐에서만 사용)
nonisolated final class MotionFileWriter: @unchecked Sendable {
    private let handle: FileHandle
    private var buffer = Data()

    init(url: URL) throws {
        FileManager.default.createFile(atPath: url.path(), contents: nil)
        handle = try FileHandle(forWritingTo: url)
        buffer.reserveCapacity(22 * 200)
    }

    func append(_ m: CMDeviceMotion, since start: TimeInterval) {
        var t = Float32(m.timestamp - start)
        withUnsafeBytes(of: &t) { buffer.append(contentsOf: $0) }
        for value in [m.userAcceleration.x * 1000, m.userAcceleration.y * 1000, m.userAcceleration.z * 1000,
                      m.rotationRate.x * 500, m.rotationRate.y * 500, m.rotationRate.z * 500,
                      m.gravity.x * 10000, m.gravity.y * 10000, m.gravity.z * 10000] {
            var v = Int16(clamping: Int(value.rounded()))
            withUnsafeBytes(of: &v) { buffer.append(contentsOf: $0) }
        }
        if buffer.count >= 22 * 150 { flush() }   // 약 3초마다 저장
    }

    func flush() {
        guard !buffer.isEmpty else { return }
        handle.seekToEndOfFile()
        handle.write(buffer)
        buffer.removeAll(keepingCapacity: true)
    }

    func close() {
        flush()
        try? handle.close()
    }
}
