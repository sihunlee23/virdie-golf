//
//  VirdieApp.swift
//  Virdie iOS 앱 타깃 (iOS 17+)
//
//  탭 구성: 플레이 / 스코어카드 / 분석 (Figma 시안 기준)
//  화면 파일: PlayView, ScorecardView, StatsView, NewRoundSheet, Theme
//

import SwiftData
import SwiftUI
import WidgetKit

@main
struct VirdieApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // 라운드가 바뀔 때마다 할 일 등록 (앱·위젯 버튼·잠금 화면 버튼·워치 입력 공통)
        RoundHooks.onChange = { round in
            WidgetCenter.shared.reloadAllTimelines()
            WatchSync.shared.send(round)
            LiveActivityManager.sync(round.isActive ? round : nil)
            FirebaseSync.shared.push(round)          // 같이 치기 라운드면 서버로
            WebShare.shared.push(round)              // 웹 공유 링크가 있으면 웹 스코어카드 갱신
        }
        WatchSync.shared.start(container: SharedStore.container)
        FirebaseSync.shared.start(container: SharedStore.container)
        SwingUploader.shared.start()             // 동의한 경우 스윙 데이터 자동 전송
    }

    var body: some Scene {
        WindowGroup {
            LaunchContainer()   // 시작 화면 → RootView
        }
        .modelContainer(SharedStore.container)
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            // 앱으로 돌아올 때: 워치에 최신 상태 전송 + Live Activity 시작/갱신
            WatchSync.shared.sendActiveRound()
            let active = try? RoundRepository.activeRound(in: SharedStore.container.mainContext)
            LiveActivityManager.sync(active)
        }
    }
}

struct RootView: View {
    @State private var tab = 0
    @State private var showNewRound = false
    @State private var showJoin = false
    @State private var joinCode = ""
    @State private var showRecovery = SharedStore.didRecoverFromFailure

    var body: some View {
        TabView(selection: $tab) {
            PlayView(showNewRound: $showNewRound, showJoin: $showJoin)
                .tabItem { Label("플레이", systemImage: "flag") }
                .tag(0)
            ScorecardTab()
                .tabItem { Label("스코어카드", systemImage: "tablecells") }
                .tag(1)
            StatsView()
                .tabItem { Label("분석", systemImage: "chart.bar") }
                .tag(2)
        }
        .tint(Theme.green)
        // 저장소를 열지 못해 새로 시작한 경우 (이전 파일은 기기에 보관됨)
        .alert("기록을 불러오지 못했어요", isPresented: $showRecovery) {
            Button("확인", role: .cancel) {}
        } message: {
            Text("저장된 기록을 여는 중 문제가 생겨 새로 시작했어요. 이전 기록 파일은 지우지 않고 보관해 두었어요. iCloud 백업이 켜져 있었다면 잠시 뒤 다시 내려받아져요.")
        }
        .sheet(isPresented: $showNewRound) {
            NewRoundSheet(onJoin: {
                // 새 라운드 시트를 닫고 초대코드 참가 화면으로
                showNewRound = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { showJoin = true }
            })
        }
        .sheet(isPresented: $showJoin, onDismiss: { joinCode = "" }) {
            JoinGameSheet(code: joinCode)
        }
        .onOpenURL { url in
            // 위젯의 "라운드 없음" 상태에서 탭하면 virdie://new-round
            if url.host == "new-round" {
                tab = 0
                showNewRound = true
            } else if url.host == "play" {
                tab = 0   // Live Activity를 탭하면 플레이 화면으로
            } else if url.host == "join" {
                // 초대 링크·QR: virdie://join?code=XXXXXX
                let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "code" })?.value ?? ""
                joinCode = code.uppercased()
                tab = 0
                showJoin = true
            }
        }
    }
}

/// 값을 바꾼 뒤 저장 + 위젯 갱신 + 워치 전송 + Live Activity 갱신을 한 번에
@MainActor
enum RoundSync {
    static func commit(_ round: Round, in context: ModelContext) {
        try? context.save()
        RoundHooks.onChange?(round)
    }
}

#Preview {
    RootView()
        .modelContainer(SharedStore.preview)
}
