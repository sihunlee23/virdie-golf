//
//  SwingUploader.swift
//  Virdie iOS 앱 타깃 — 워치에서 받은 스윙 데이터를 개발자에게 자동 전송 (사용자가 동의한 경우만)
//
//  Firestore 구조 (Firestore 문서는 1MB 제한이 있어서 파일을 조각내 저장)
//    swingUploads/{uploadId}
//      ownerUID, nickname, session, fileName, bytes, chunkCount, complete, createdAt,
//      appVersion, build, device, osVersion
//    swingUploads/{uploadId}/chunks/{0,1,2...}
//      index, data(Bytes, 최대 700KB)
//
//  - 보안 규칙: 누구나 자기 것만 "올리기"만 가능, 읽기는 아무도 못 함
//    → 개발자는 Firebase 콘솔의 서비스 계정 키 + Tools/download_swing_data.py 로 내려받음
//  - 이미 올린 파일은 기기에 기록해 두고(virdie.swingUpload.done) 다시 올리지 않음
//  - 와이파이/셀룰러 상관없이 올리지만 파일당 수백 KB 수준이라 부담이 적음
//

import Foundation
import SwiftUI
import UIKit

/// 동의 상태 (처음 한 번 묻고, 설정에서 언제든 끌 수 있음)
enum SwingUploadConsent {
    private static let key = "virdie.swingUpload.consent"   // 없음 = 아직 안 물어봄

    static var hasAsked: Bool { UserDefaults.standard.object(forKey: key) != nil }
    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set {
            UserDefaults.standard.set(newValue, forKey: key)
            if newValue { Task { @MainActor in SwingUploader.shared.uploadPending() } }
        }
    }
}

#if canImport(FirebaseFirestore) && canImport(FirebaseAuth)
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class SwingUploader {
    static let shared = SwingUploader()

    static let chunkSize = 700_000
    private static let doneKey = "virdie.swingUpload.done"

    private var isUploading = false
    private var observer: NSObjectProtocol?

    /// 앱 시작 시 한 번 — 밀린 파일 올리기 + 새 파일 도착 감시
    func start() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: .swingDataReceived, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { SwingUploader.shared.uploadPending() }
        }
        // Firebase 로그인이 끝날 시간을 조금 줌
        Task {
            try? await Task.sleep(for: .seconds(5))
            uploadPending()
        }
    }

    /// 동의했고 아직 안 올린 파일이 있으면 순서대로 올림
    func uploadPending() {
        guard SwingUploadConsent.isOn, FirebaseSync.isAvailable, !isUploading else { return }
        let files = pendingFiles()
        guard !files.isEmpty else { return }
        isUploading = true
        Task {
            defer { isUploading = false }
            guard let uid = try? await FirebaseSync.shared.signIn() else { return }
            for (session, file) in files {
                do {
                    try await upload(file, session: session, uid: uid)
                    markDone(session: session, file: file)
                } catch {
                    print("⚠️ [스윙 전송] 실패 \(session)/\(file.lastPathComponent): \(error.localizedDescription)")
                    break   // 통신 문제면 다음 기회(앱 실행/새 파일 도착)에 다시
                }
            }
        }
    }

    private func upload(_ file: URL, session: String, uid: String) async throws {
        var data = try Data(contentsOf: file)
        // 개인정보: 위치 좌표는 보내지 않음 → 첫 위치 기준 상대 거리(m)로 바꿔서 전송
        if file.pathExtension == "jsonl" { data = Self.stripCoordinates(data) }
        let chunkCount = max(1, Int(ceil(Double(data.count) / Double(Self.chunkSize))))
        let db = Firestore.firestore()
        let doc = db.collection("swingUploads").document()
        let info = Bundle.main.infoDictionary
        try await doc.setData([
            "ownerUID": uid,
            "nickname": String((UserDefaults.standard.string(forKey: "virdie.myName") ?? "").prefix(30)),   // 규칙: 30자 이하
            "session": String(session.prefix(100)),
            "fileName": String(file.lastPathComponent.prefix(100)),
            "bytes": data.count,
            "chunkCount": chunkCount,
            "complete": false,
            "createdAt": FieldValue.serverTimestamp(),
            "appVersion": info?["CFBundleShortVersionString"] as? String ?? "",
            "build": info?["CFBundleVersion"] as? String ?? "",
            "device": Self.deviceModel,
            "osVersion": UIDevice.current.systemVersion,
        ])
        for index in 0..<chunkCount {
            let start = index * Self.chunkSize
            let end = min(start + Self.chunkSize, data.count)
            try await doc.collection("chunks").document("\(index)").setData([
                "index": index,
                "data": data.subdata(in: start..<end),
            ])
        }
        try await doc.updateData(["complete": true])
        print("[스윙 전송] 완료 \(session)/\(file.lastPathComponent) (\(data.count) bytes, \(chunkCount)조각)")
    }

    /// events.jsonl 의 lat/lon 을 지우고, 그 세션 첫 위치에서 동(dx)·북(dy) 방향으로 몇 m인지만 남김
    /// → 샷 간 거리 분석은 그대로 가능하지만 실제 장소는 알 수 없음
    nonisolated static func stripCoordinates(_ data: Data) -> Data {
        var origin: (lat: Double, lon: Double)?
        var output = Data()
        for line in data.split(separator: 0x0A) where !line.isEmpty {
            guard var event = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any] else { continue }
            if let lat = event["lat"] as? Double, let lon = event["lon"] as? Double {
                if origin == nil { origin = (lat, lon) }
                let o = origin!
                event["dx"] = Int(((lon - o.lon) * cos(o.lat * .pi / 180) * 111_320).rounded())
                event["dy"] = Int(((lat - o.lat) * 110_540).rounded())
            }
            event.removeValue(forKey: "lat")
            event.removeValue(forKey: "lon")
            guard let clean = try? JSONSerialization.data(withJSONObject: event, options: [.sortedKeys]) else { continue }
            output.append(clean)
            output.append(0x0A)
        }
        return output
    }

    // MARK: 올린 파일 기록

    private var done: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: Self.doneKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: Self.doneKey) }
    }

    private func markDone(session: String, file: URL) {
        done.insert("\(session)/\(file.lastPathComponent)")
    }

    private func pendingFiles() -> [(String, URL)] {
        let done = self.done
        var result: [(String, URL)] = []
        for folder in SwingDataFiles.sessions() {
            let session = folder.lastPathComponent
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
            where !done.contains("\(session)/\(file.lastPathComponent)") {
                result.append((session, file))
            }
        }
        return result
    }

    /// 이 기기에서 아직 안 보낸 파일 수 (설정 화면 표시용)
    var pendingCount: Int { pendingFiles().count }

    private static var deviceModel: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

#else

/// Firebase 패키지가 없을 때 — 전송 기능만 꺼짐
@MainActor
final class SwingUploader {
    static let shared = SwingUploader()
    func start() {}
    func uploadPending() {}
    var pendingCount: Int { 0 }
}

#endif

// MARK: - 처음 한 번 동의 받기

/// 스윙 데이터가 처음 도착했을 때 한 번만 뜨는 안내
struct SwingUploadConsentSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.green)
                .frame(width: 60, height: 60)
                .background(Theme.greenSoft, in: Circle())
                .padding(.top, 8)

            Text("스윙 데이터를 보내 주시겠어요?")
                .font(.system(size: 24, weight: .heavy))
                .foregroundStyle(Theme.ink)

            Text("보내 주신 데이터로 '자동 타수 제안'이 더 정확해져요.")
                .font(.system(size: 17))
                .foregroundStyle(Theme.ink)

            VStack(alignment: .leading, spacing: 10) {
                bullet("checkmark.circle.fill", "워치 손목 움직임(가속도·회전)과 감지·입력 기록")
                bullet("checkmark.circle.fill", "골프장 이름, 샷 사이 상대 거리, GPS 정확도, 앱 버전, 기기 종류, 닉네임")
                bullet("xmark.circle.fill", "실명·연락처·위치 좌표(위도·경도)는 보내지 않아요", tint: Theme.secondary)
                bullet("gearshape.fill", "홈의 '스윙 데이터' 카드에서 언제든 끌 수 있어요", tint: Theme.secondary)
                Link(destination: AppLinks.privacyPolicy) {
                    Label("개인정보처리방침 보기", systemImage: "doc.text")
                        .font(.system(size: 15, weight: .semibold))
                }
                .tint(Theme.green)
            }
            .padding(16)
            .background(Theme.greenSoft.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            Spacer(minLength: 0)

            Button {
                SwingUploadConsent.isOn = true
                dismiss()
            } label: {
                Text("동의하고 보내기")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.green, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PressScaleStyle())

            Button {
                SwingUploadConsent.isOn = false
                dismiss()
            } label: {
                Text("보내지 않기")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
        }
        .padding(24)
        .presentationDetents([.large])
        .interactiveDismissDisabled()
    }

    private func bullet(_ icon: String, _ text: String, tint: Color = Theme.green) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.top, 2)
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
