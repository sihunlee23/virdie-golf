//
//  FirstTimeTip.swift
//  Virdie iOS 앱 타깃 — 기능을 처음 쓸 때 한 번만 보여 주는 안내
//
//  사용법
//    someView.firstTimeTip(.playRound)              // 화면 위에 카드로 표시
//    TipCard(tip: .greenSetup) { ... }              // 직접 배치
//  "알겠어요"를 누르면 다시 나오지 않습니다. (설정 → '안내 다시 보기'로 초기화)
//

import SwiftUI

/// 처음 한 번 보여 줄 안내 목록
enum FirstTip: String, CaseIterable {
    case playRound      // 첫 라운드 기록 화면
    case courseMap      // 홀 지도 처음 열 때
    case greenSetup     // 그린 위치 설정 지도 처음 열 때
    case afterFirstRound // 첫 라운드를 마친 뒤 홈

    var icon: String {
        switch self {
        case .playRound: "hand.tap.fill"
        case .courseMap: "map.fill"
        case .greenSetup: "flag.fill"
        case .afterFirstRound: "lightbulb.fill"
        }
    }

    var title: String {
        switch self {
        case .playRound: "이렇게 기록해요"
        case .courseMap: "지도 사용법"
        case .greenSetup: "그린 위치 찍는 법"
        case .afterFirstRound: "다음 라운드 팁"
        }
    }

    /// 한 줄씩 보여 줄 안내 (짧게)
    var lines: [String] {
        switch self {
        case .playRound:
            ["공 옆에서, 치기 직전에 + 를 눌러 주세요",
             "퍼트·벌타는 아래 − / + 로 기록해요",
             "오른쪽 '그린까지' 버튼을 누르면 지도에서 거리를 재고 그린 핀을 찍을 수 있어요"]
        case .courseMap:
            ["지도를 누르면 그 지점까지 거리가 나와요",
             "그 지점에서 그린까지 거리도 함께 알려 줘요",
             "그린 위치가 틀리면 눌러서 바로 고칠 수 있어요"]
        case .greenSetup:
            ["지도를 밀고, 두 손가락으로 벌려 크게 확대해요",
             "그린(밝은 초록 잔디) 가운데를 한 번 눌러요",
             "'다음 홀'을 눌러 홀마다 반복해요"]
        case .afterFirstRound:
            ["새 라운드에서 골프장을 고르면 '그린 위치' 카드가 나와요",
             "미리 찍어 두면 첫 홀부터 그린까지 거리가 나와요"]
        }
    }

    private var key: String { "virdie.tip." + rawValue }
    var isDone: Bool { UserDefaults.standard.bool(forKey: key) }
    func markDone() { UserDefaults.standard.set(true, forKey: key) }

    /// 모든 안내를 다시 보이게
    static func resetAll() {
        allCases.forEach { UserDefaults.standard.removeObject(forKey: $0.key) }
    }
}

/// 안내 카드 (큰 글씨)
struct TipCard: View {
    let tip: FirstTip
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: tip.icon)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Theme.green, in: Circle())
                Text(tip.title)
                    .font(.system(size: 19, weight: .heavy))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(tip.lines.enumerated()), id: \.offset) { index, line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1)")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.green)
                            .frame(width: 22, height: 22)
                            .background(Theme.greenSoft, in: Circle())
                        Text(line)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Button(action: onClose) {
                Text("알겠어요")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.green, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
            .strokeBorder(Theme.green.opacity(0.35), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
    }
}

private struct FirstTimeTipModifier: ViewModifier {
    let tip: FirstTip
    let alignment: Alignment
    let isActive: Bool
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: alignment) {
                if visible {
                    ZStack(alignment: alignment) {
                        // 뒤를 살짝 어둡게 → 눈에 띄게, 탭하면 닫힘
                        Color.black.opacity(0.25)
                            .ignoresSafeArea()
                            .onTapGesture(perform: close)
                        TipCard(tip: tip, onClose: close)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                    }
                    .transition(.opacity)
                }
            }
            .onAppear { if isActive && !tip.isDone && GuideSettings.isEnabled { visible = true } }
            .onChange(of: isActive) { _, active in
                if active && !tip.isDone && GuideSettings.isEnabled { withAnimation { visible = true } }
            }
    }

    private func close() {
        tip.markDone()
        withAnimation(.easeOut(duration: 0.2)) { visible = false }
    }
}

extension View {
    /// 이 화면을 처음 볼 때 한 번만 안내 카드를 띄움
    func firstTimeTip(_ tip: FirstTip, alignment: Alignment = .center, isActive: Bool = true) -> some View {
        modifier(FirstTimeTipModifier(tip: tip, alignment: alignment, isActive: isActive))
    }
}
