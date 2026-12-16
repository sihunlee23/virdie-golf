//
//  FeatureTourView.swift
//  Virdie iOS 앱 타깃 — 처음 실행할 때 보여 주는 기능 소개 (설정 → 'Virdie 소개 다시 보기')
//

import SwiftUI

struct FeatureTourView: View {
    /// 마지막 장에서 "시작하기"를 누르면 호출
    var onFinish: () -> Void
    @State private var page = 0

    private struct Page: Identifiable {
        let id: Int
        let icon: String
        let title: String
        let lines: [String]
        var highlight: String? = nil
    }

    private let pages: [Page] = [
        Page(id: 0, icon: "plus.circle.fill", title: "치기 직전에\n+ 한 번",
             lines: ["공 옆에서, 치기 직전에 + 를 눌러요",
                     "그 자리가 샷 위치로 저장돼 비거리가 계산돼요",
                     "퍼트·벌타는 아래 − / + 로 기록해요"],
             highlight: "카트로 돌아가서 누르면 위치가 틀려져요"),
        Page(id: 1, icon: "applewatch", title: "워치가\n스윙을 알아봐요",
             lines: ["스윙·퍼트를 하면 워치가 진동하며 \"+1?\"을 물어봐요",
                     "맞으면 +1, 아니면 '아니요'를 눌러요",
                     "홀 이동은 아래 버튼, 옆으로 밀면 거리·메뉴"],
             highlight: "+ 를 미리 눌렀다면 다시 묻지 않아요"),
        Page(id: 2, icon: "flag.fill", title: "그린까지\n남은 거리",
             lines: ["플레이 화면 오른쪽 '그린까지' 버튼을 눌러 보세요",
                     "지도에서 원하는 곳까지 거리를 재고 그린 핀을 찍어요",
                     "골프장을 고를 때 미리 찍어 두면 첫 홀부터 거리가 나와요"],
             highlight: "거리는 그린 가운데 기준이에요. 깃발 위치는 매일 바뀌어 반영되지 않아요"),
        Page(id: 3, icon: "person.2.fill", title: "골프장 자동 인식\n같이 기록하기",
             lines: ["근처 골프장을 찾아 홀별 파를 채워요",
                     "새 라운드에서 '혼자 기록' 또는 '같이 기록하기'를 골라요",
                     "초대코드를 받았다면 홈의 '초대코드로 참가'를 눌러요"],
             highlight: "같이 기록할 때 각자 앱으로 기록한 타수는 본인만 고칠 수 있어요"),
    ]

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    if page < pages.count - 1 {
                        Button("건너뛰기", action: onFinish)
                            .font(.system(size: 17, weight: .semibold))
                            .tint(Theme.secondary)
                    }
                }
                .frame(height: 44)
                .padding(.horizontal, 20)

                TabView(selection: $page) {
                    ForEach(pages) { item in
                        pageView(item).tag(item.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                Button {
                    if page < pages.count - 1 {
                        withAnimation(.snappy) { page += 1 }
                    } else {
                        onFinish()
                    }
                } label: {
                    Text(page < pages.count - 1 ? "다음" : "시작하기")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(Theme.green, in: Capsule())
                }
                .buttonStyle(PressScaleStyle())
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
        }
    }

    private func pageView(_ item: Page) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                // 실제 화면을 닮은 작은 그림 + 기능 위치에서 깜빡이는 표시
                // (빨리 넘겨도 "어디를 누르는지"가 눈에 남도록)
                TourMockup(page: item.id)
                    .padding(.top, 12)

                Text(item.title)
                    .font(.system(size: 32, weight: .heavy))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)

                VStack(alignment: .leading, spacing: 16) {
                    ForEach(item.lines, id: \.self) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Theme.green)
                            Text(line)
                                .font(.system(size: 19, weight: .medium))
                                .foregroundStyle(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .virdieCard(padding: 20)

                if let highlight = item.highlight {
                    Label {
                        Text(highlight)
                            .font(.system(size: 17, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "lightbulb.fill")
                    }
                    .foregroundStyle(Theme.birdieText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Theme.birdie.opacity(0.1),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 48)
        }
        .scrollIndicators(.hidden)
    }
}

/// 소개 화면의 미니 화면 그림 — 각 장에서 설명하는 버튼 위치를 주황 테두리로 깜빡여 강조
private struct TourMockup: View {
    let page: Int

    var body: some View {
        Group {
            switch page {
            case 0: plusScreen
            case 1: watchScreen
            case 2: greenScreen
            default: homeScreen
            }
        }
        .frame(height: 190)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func phone<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 10) { content() }
            .padding(14)
            .frame(width: 230, height: 190)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Theme.secondary.opacity(0.25), lineWidth: 2))
    }

    private func bar(_ width: CGFloat, _ opacity: Double = 0.18) -> some View {
        Capsule().fill(Theme.secondary.opacity(opacity)).frame(width: width, height: 8)
    }

    private func highlight(cornerRadius: CGFloat = 999) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(Theme.birdie, lineWidth: 3)
            .padding(-7)
            .modifier(Pulse())
    }

    // 1장: 가운데 큰 + 버튼
    private var plusScreen: some View {
        phone {
            HStack { bar(70, 0.35); Spacer(); bar(40) }
            HStack(spacing: 18) {
                Circle().fill(Theme.greenSoft).frame(width: 34, height: 34)
                    .overlay(Image(systemName: "minus").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.green))
                Text("4").font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(Theme.ink)
                Circle().fill(Theme.green).frame(width: 54, height: 54)
                    .overlay(Image(systemName: "plus").font(.system(size: 24, weight: .heavy)).foregroundStyle(.white))
                    .overlay(highlight())
            }
            .padding(.vertical, 6)
            HStack(spacing: 8) {
                Capsule().fill(Theme.greenSoft).frame(height: 26)
                Capsule().fill(Theme.greenSoft).frame(height: 26)
            }
        }
    }

    // 2장: 워치의 "+1?" 제안
    private var watchScreen: some View {
        VStack(spacing: 8) {
            Text("+1?").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(.white)
            HStack(spacing: 8) {
                Capsule().fill(Theme.green).frame(width: 54, height: 26)
                    .overlay(Text("+1").font(.system(size: 13, weight: .bold)).foregroundStyle(.white))
                    .overlay(highlight())
                Capsule().fill(Color.white.opacity(0.2)).frame(width: 54, height: 26)
                    .overlay(Text("아니요").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white))
            }
        }
        .frame(width: 150, height: 170)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 40, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Image(systemName: "waveform").font(.system(size: 22, weight: .bold))
                .foregroundStyle(Theme.birdie).offset(x: 26, y: 10)
        }
    }

    // 3장: 오른쪽 '그린까지' 버튼
    private var greenScreen: some View {
        phone {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("3번 홀").font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.ink)
                    bar(70); bar(50)
                }
                Spacer()
                VStack(spacing: 3) {
                    Text("그린까지").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.secondary)
                    Text("142").font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(Theme.green)
                    Text("지도·핀 ›").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Theme.green, in: Capsule())
                }
                .padding(8)
                .background(Theme.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(highlight(cornerRadius: 16))
            }
            Spacer()
            Circle().fill(Theme.green.opacity(0.35)).frame(width: 46, height: 46)
        }
    }

    // 4장: 홈의 두 시작 버튼
    private var homeScreen: some View {
        phone {
            bar(90, 0.35).frame(maxWidth: .infinity, alignment: .leading)
            Spacer()
            Capsule().fill(Theme.green).frame(height: 38)
                .overlay(Label("새 라운드 시작", systemImage: "flag.fill").font(.system(size: 13, weight: .bold)).foregroundStyle(.white))
            Capsule().fill(Theme.greenSoft).frame(height: 34)
                .overlay(Label("초대코드로 참가", systemImage: "person.2").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.green))
                .overlay(highlight())
        }
    }
}

private struct Pulse: ViewModifier {
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(on ? 1.08 : 1)
            .opacity(on ? 0.45 : 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

/// 처음 실행: 기능 소개 → (닉네임이 없으면) 닉네임 설정
struct FirstLaunchFlow: View {
    @AppStorage("virdie.myName") private var savedName = ""
    @AppStorage("virdie.tourDone") private var tourDone = false
    @Environment(\.dismiss) private var dismiss
    @State private var showNickname = false

    var body: some View {
        if showNickname {
            NicknameView(isOnboarding: true)
                .transition(.move(edge: .trailing))
        } else {
            FeatureTourView {
                tourDone = true
                if savedName.isEmpty {
                    withAnimation(.snappy) { showNickname = true }
                } else {
                    dismiss()
                }
            }
        }
    }
}

#Preview("기능 소개") {
    FeatureTourView {}
}
