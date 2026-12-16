//
//  StatusStrip.swift
//  Virdie iOS 앱 타깃 — 플레이 화면 위쪽의 작은 상태 줄 (워치 · GPS · iCloud 백업)
//  + 라운드 시작 때 워치 앱이 자동으로 열렸는지 알려 주는 안내
//

import SwiftUI
import WatchConnectivity

/// 아이폰에서 라운드를 시작할 때 워치 앱을 깨운 결과 (WatchLauncher가 기록)
@MainActor @Observable
final class WatchLaunchStatus {
    static let shared = WatchLaunchStatus()

    enum State: Equatable {
        case idle
        case launching
        case started
        case failed
        case notInstalled
        case noWatch
    }

    private(set) var state: State = .idle
    private(set) var changedAt = Date.distantPast

    func set(_ newState: State) {
        state = newState
        changedAt = .now
    }
}

// MARK: - 상태 줄

struct StatusStrip: View {
    private var locator: ShotLocator { .shared }
    private var launch: WatchLaunchStatus { .shared }
    @State private var expanded = false

    private struct Chip {
        let icon: String
        let text: String
        let color: Color
        let help: String
    }

    var body: some View {
        // 워치 연결·iCloud는 알림이 없어서 5초마다 다시 확인
        TimelineView(.periodic(from: .now, by: 5)) { _ in
            let chips = [watchChip, gpsChip, backupChip].compactMap { $0 }
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    withAnimation(.snappy) { expanded.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        ForEach(chips.indices, id: \.self) { index in
                            chipView(chips[index])
                        }
                        Spacer(minLength: 0)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Theme.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chips.map(\.text).joined(separator: ", "))
                .accessibilityHint("눌러서 상태 설명 보기")

                if expanded {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(chips.indices, id: \.self) { index in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: chips[index].icon)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(chips[index].color)
                                    .frame(width: 18)
                                Text(chips[index].help)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private func chipView(_ chip: Chip) -> some View {
        HStack(spacing: 4) {
            Image(systemName: chip.icon)
                .font(.system(size: 11, weight: .bold))
            Text(chip.text)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(chip.color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(chip.color.opacity(0.12), in: Capsule())
    }

    // MARK: 워치

    private var watchChip: Chip? {
        guard WCSession.isSupported() else { return nil }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired else { return nil }   // 워치 없는 사용자에겐 숨김
        if !session.isWatchAppInstalled {
            return Chip(icon: "applewatch.slash", text: "워치 앱 없음", color: Theme.secondary,
                        help: "워치에 Virdie가 설치되지 않았어요. 아이폰의 Watch 앱 → Virdie → '설치'를 누르면 워치에서도 기록할 수 있어요.")
        }
        if session.isReachable {
            return Chip(icon: "applewatch", text: "워치 연결됨", color: Theme.green,
                        help: "워치와 연결돼 있어요. 어느 쪽에서 기록해도 바로 맞춰져요.")
        }
        if launch.state == .failed {
            return Chip(icon: "applewatch.radiowaves.left.and.right", text: "워치 열리지 않음", color: Theme.birdie,
                        help: "워치 앱을 자동으로 열지 못했어요. 워치를 차고 잠금을 푼 뒤 워치에서 Virdie를 직접 열어 주세요.")
        }
        return Chip(icon: "applewatch", text: "워치 대기", color: Theme.secondary,
                    help: "워치 앱이 잠시 쉬는 중이에요. 손목을 들거나 워치에서 Virdie를 열면 다시 연결돼요. 기록은 연결되면 자동으로 맞춰져요.")
    }

    // MARK: GPS

    private var gpsChip: Chip {
        if locator.isDenied {
            return Chip(icon: "location.slash.fill", text: "위치 꺼짐", color: Theme.birdie,
                        help: "위치 권한이 꺼져 있어 거리 표시와 샷 위치 기록이 안 돼요. 설정 → Virdie → 위치에서 '앱을 사용하는 동안'을 골라 주세요.")
        }
        guard let fix = locator.latest else {
            return Chip(icon: "location", text: "GPS 찾는 중", color: Theme.secondary,
                        help: "위치를 찾고 있어요. 하늘이 트인 곳에서 더 빨리 잡혀요.")
        }
        if locator.isStale {
            return Chip(icon: "location", text: "GPS 갱신 중", color: Theme.secondary,
                        help: "마지막 위치가 조금 지났어요. 거리 숫자는 마지막 위치 기준이에요.")
        }
        let accuracy = Int(fix.horizontalAccuracy.rounded())
        if accuracy <= 15 {
            return Chip(icon: "location.fill", text: "GPS 좋음", color: Theme.green,
                        help: "위치 오차 약 ±\(accuracy)m. 거리를 믿고 써도 돼요.")
        }
        if accuracy <= 30 {
            return Chip(icon: "location.fill", text: "GPS 보통", color: Theme.green,
                        help: "위치 오차 약 ±\(accuracy)m. 거리에 몇 m 차이가 있을 수 있어요.")
        }
        return Chip(icon: "location.fill", text: "GPS 약함", color: Theme.birdie,
                    help: "위치 오차 약 ±\(accuracy)m. 나무 아래·건물 옆이면 거리가 크게 틀릴 수 있어요.")
    }

    // MARK: 백업

    private var backupChip: Chip {
        let status = BackupStatus.current
        return status.isOn
            ? Chip(icon: "icloud.fill", text: "백업 중", color: Theme.green,
                   help: "기록이 내 iCloud에 자동으로 백업되고 있어요.")
            : Chip(icon: "icloud.slash", text: "백업 꺼짐", color: Theme.secondary,
                   help: "iCloud 백업이 꺼져 있어요(\(status.text)). 기록은 이 기기에만 저장돼요. 아이폰 설정에서 iCloud에 로그인하면 자동으로 켜져요.")
    }
}

// MARK: - 라운드 시작 때 워치 안내 (몇 초 보였다가 사라짐, 실패는 닫을 때까지)

struct WatchLaunchBanner: View {
    private var launch: WatchLaunchStatus { .shared }
    @State private var dismissedAt: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let message = message(now: context.date) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: message.icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(message.color)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(message.title)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.ink)
                        if let detail = message.detail {
                            Text(detail)
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    Button {
                        withAnimation { dismissedAt = .now }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.secondary)
                            .frame(width: 28, height: 28)
                    }
                    .accessibilityLabel("닫기")
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: launch.changedAt)
    }

    private struct Message {
        let icon: String
        let color: Color
        let title: String
        let detail: String?
    }

    private func message(now: Date) -> Message? {
        if let dismissedAt, dismissedAt > launch.changedAt { return nil }
        let age = now.timeIntervalSince(launch.changedAt)
        switch launch.state {
        case .launching where age < 15:
            return Message(icon: "applewatch.radiowaves.left.and.right", color: Theme.green,
                           title: "워치 앱을 여는 중…", detail: nil)
        case .started where age < 6:
            return Message(icon: "checkmark.circle.fill", color: Theme.green,
                           title: "워치에서도 라운드가 시작됐어요", detail: "워치 앱을 따로 열 필요 없어요.")
        case .failed where age < 120:
            return Message(icon: "exclamationmark.circle.fill", color: Theme.birdie,
                           title: "워치 앱을 자동으로 열지 못했어요",
                           detail: "워치를 차고 잠금을 푼 뒤 워치에서 Virdie를 열어 주세요. 기록은 아이폰에서 계속돼요.")
        case .notInstalled where age < 20:
            return Message(icon: "applewatch.slash", color: Theme.secondary,
                           title: "워치에 Virdie가 없어요",
                           detail: "아이폰의 Watch 앱 → Virdie → '설치'를 누르면 워치로도 기록할 수 있어요.")
        default:
            return nil
        }
    }
}
