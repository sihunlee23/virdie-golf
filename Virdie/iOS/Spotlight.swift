//
//  Spotlight.swift
//  Virdie iOS 앱 타깃 — 처음 쓰는 화면에서 "여기에 이 기능이 있어요" 하이라이트
//
//  화면을 살짝 어둡게 하고, 해당 버튼만 밝게 뚫어서 테두리가 깜빡이며 짧은 설명을 붙입니다.
//  빠르게 넘겨도 "어디에 무엇이 있는지" 위치가 눈에 남도록 하는 게 목적이에요.
//
//  사용법
//    버튼.spotlightAnchor(.plusButton)                      // 하이라이트할 위치 표시
//    화면.spotlightTour("play", steps: [...])               // 처음 한 번 순서대로 보여 주기
//  화면을 탭하면 다음, "건너뛰기"로 끝. 본 투어는 다시 나오지 않음 (설정 → '안내를 처음부터 다시 보기'로 초기화, '처음 사용 안내 표시'를 끄면 안 나옴)
//

import SwiftUI

/// 하이라이트할 수 있는 위치
enum SpotlightID: String, CaseIterable, Hashable {
    case plusButton, puttPill, greenButton, nextHole, holeChips
    case newRoundButton, joinButton, helpButton
    case greenCard, nineChoice
    case mapInfo
}

struct SpotlightStep {
    let id: SpotlightID
    let title: String
    let message: String
}

private struct SpotlightAnchorKey: PreferenceKey {
    static var defaultValue: [SpotlightID: Anchor<CGRect>] = [:]
    static func reduce(value: inout [SpotlightID: Anchor<CGRect>], nextValue: () -> [SpotlightID: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// 이 뷰의 위치를 하이라이트 대상으로 등록
    func spotlightAnchor(_ id: SpotlightID) -> some View {
        anchorPreference(key: SpotlightAnchorKey.self, value: .bounds) { [id: $0] }
    }

    /// 처음 한 번, steps 순서대로 하이라이트 (key가 같으면 다시 나오지 않음)
    func spotlightTour(_ key: String, steps: [SpotlightStep], isActive: Bool = true) -> some View {
        modifier(SpotlightTourModifier(key: key, steps: steps, isActive: isActive))
    }
}

enum SpotlightStore {
    private static let prefix = "virdie.spot."
    static func isDone(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: prefix + key) }
    static func markDone(_ key: String) { UserDefaults.standard.set(true, forKey: prefix + key) }
    static func resetAll() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

private struct SpotlightTourModifier: ViewModifier {
    let key: String
    let steps: [SpotlightStep]
    let isActive: Bool
    @State private var index = 0
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .overlayPreferenceValue(SpotlightAnchorKey.self) { anchors in
                GeometryReader { proxy in
                    if visible, steps.indices.contains(index), let anchor = anchors[steps[index].id] {
                        SpotlightOverlay(rect: proxy[anchor].insetBy(dx: -8, dy: -8),
                                         container: proxy.size,
                                         step: steps[index],
                                         position: index + 1,
                                         total: steps.count,
                                         onNext: next,
                                         onSkip: finish)
                            .transition(.opacity)
                            .id(index)
                    }
                }
                .ignoresSafeArea(.keyboard)
            }
            .task(id: isActive) {
                guard isActive, GuideSettings.isEnabled, !SpotlightStore.isDone(key) else { return }
                // 화면이 자리 잡은 뒤에 시작
                try? await Task.sleep(for: .milliseconds(500))
                withAnimation(.easeOut(duration: 0.25)) { visible = true }
            }
    }

    private func next() {
        if index + 1 < steps.count {
            withAnimation(.easeInOut(duration: 0.25)) { index += 1 }
        } else {
            finish()
        }
    }

    private func finish() {
        SpotlightStore.markDone(key)
        withAnimation(.easeOut(duration: 0.2)) { visible = false }
    }
}

/// 어두운 막 + 뚫린 부분 + 깜빡이는 테두리 + 설명 말풍선
private struct SpotlightOverlay: View {
    let rect: CGRect
    let container: CGSize
    let step: SpotlightStep
    let position: Int
    let total: Int
    let onNext: () -> Void
    let onSkip: () -> Void
    @State private var pulse = false

    var body: some View {
        let showBelow = rect.midY < container.height * 0.55
        ZStack(alignment: .topLeading) {
            // 막 (뚫린 곳 제외)
            Path { path in
                path.addRect(CGRect(origin: .zero, size: container).insetBy(dx: -200, dy: -200))
                path.addRoundedRect(in: rect, cornerSize: CGSize(width: 18, height: 18))
            }
            .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
            .contentShape(Rectangle())
            .onTapGesture(perform: onNext)

            // 깜빡이는 테두리
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.birdie, lineWidth: 3)
                .frame(width: rect.width, height: rect.height)
                .scaleEffect(pulse ? 1.06 : 1)
                .opacity(pulse ? 0.55 : 1)
                .position(x: rect.midX, y: rect.midY)
                .allowsHitTesting(false)

            // 설명 말풍선
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(step.title)
                        .font(.system(size: 18, weight: .heavy))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Text("\(position)/\(total)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.secondary)
                }
                Text(step.message)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("건너뛰기", action: onSkip)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                    Button(action: onNext) {
                        Text(position == total ? "시작하기" : "다음")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(Theme.green, in: Capsule())
                    }
                }
                .padding(.top, 2)
            }
            .padding(16)
            .frame(width: min(container.width - 32, 380))
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
            .position(x: container.width / 2,
                      y: showBelow ? min(rect.maxY + 90, container.height - 90)
                                   : max(rect.minY - 90, 90))
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { pulse = true }
        }
    }
}

/// 소개 화면용: 기능 위치를 보여 주는 작은 그림 위에서 깜빡이는 동그라미
struct PulseRing: View {
    var color: Color = Theme.birdie
    @State private var animate = false

    var body: some View {
        Circle()
            .strokeBorder(color, lineWidth: 3)
            .scaleEffect(animate ? 1.25 : 0.95)
            .opacity(animate ? 0.2 : 1)
            .onAppear {
                withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) { animate = true }
            }
            .allowsHitTesting(false)
    }
}
