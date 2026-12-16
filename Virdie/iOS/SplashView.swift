//
//  SplashView.swift
//  Virdie iOS 앱 타깃 — 앱 시작 화면
//
//  아이콘이 살짝 커지며 나타난 뒤, 잠시 후 플레이 화면으로 부드럽게 넘어갑니다.
//  배경을 앱 배경색(Theme.background)과 같게 해서 시스템 실행 화면 → 시작 화면 → 앱으로
//  넘어갈 때 번쩍임이 없도록 했습니다.
//

import SwiftUI

struct SplashView: View {
    @State private var appeared = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 18) {
                // 새 워드마크 로고 (라이트: 초록 글씨, 다크: 흰 글씨)
                VirdieWordmark(height: 80)
                    .scaleEffect(appeared ? 1 : 0.8)
                    .opacity(appeared ? 1 : 0)

                VStack(spacing: 6) {
                    Text("VIRTUAL CADDIE")
                        .font(.system(size: 13, weight: .semibold))
                        .tracking(3)
                        .foregroundStyle(Theme.secondary)
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 10)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) {
                appeared = true
            }
        }
    }
}

/// 시작 화면을 잠깐 보여 준 뒤 앱 본 화면(RootView)으로 넘어가는 컨테이너
struct LaunchContainer: View {
    @State private var showSplash = true
    /// 처음 실행이면 시작 화면 다음에 기능 소개 → 닉네임 설정
    @AppStorage("virdie.myName") private var savedName = ""
    /// 기능 소개를 본 적 있는지
    @AppStorage("virdie.tourDone") private var tourDone = false
    @State private var showOnboarding = false

    var body: some View {
        ZStack {
            // 시작 화면이 떠 있는 동안 뒤에서 미리 준비
            RootView()

            if showSplash {
                SplashView()
                    .transition(.opacity.combined(with: .scale(scale: 1.05)))
                    .zIndex(1)
            }
        }
        .task {
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(.easeOut(duration: 0.4)) { showSplash = false }
            if savedName.isEmpty || !tourDone { showOnboarding = true }
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            FirstLaunchFlow()
        }
    }
}

#Preview("시작 화면") {
    SplashView()
}
