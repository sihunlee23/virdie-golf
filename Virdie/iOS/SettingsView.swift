//
//  SettingsView.swift
//  Virdie iOS 앱 타깃 — 설정 화면 (홈 오른쪽 위 톱니바퀴)
//
//  프로필 · 데이터 전송 · 백업 · 안내/튜토리얼 · 정보를 한곳에 모음
//

import SwiftUI

/// 처음 사용 안내(팁 카드·하이라이트) 표시 여부 — 설정에서 끄면 어디서도 안 나옴
enum GuideSettings {
    static let key = "virdie.guides.enabled"
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("virdie.myName") private var savedName = ""
    @AppStorage(GuideSettings.key) private var guidesEnabled = true
    @State private var uploadOn = SwingUploadConsent.isOn
    @State private var showTour = false
    @State private var resetDone = false

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                // 프로필
                Section {
                    NavigationLink {
                        NicknameView(isOnboarding: false)
                            .toolbar(.hidden, for: .navigationBar)
                    } label: {
                        LabeledContent {
                            Text(savedName.isEmpty ? "설정 안 함" : savedName)
                                .foregroundStyle(Theme.secondary)
                        } label: {
                            Label("닉네임", systemImage: "person.crop.circle")
                        }
                    }
                } header: {
                    Text("프로필")
                } footer: {
                    Text("같이 기록하기에서 일행에게 보이는 이름이에요.")
                }

                // 데이터 전송
                Section {
                    if FirebaseSync.isAvailable {
                        Toggle(isOn: $uploadOn) {
                            Label("스윙 데이터 자동 전송", systemImage: "waveform.path.ecg")
                        }
                        .tint(Theme.green)
                        .onChange(of: uploadOn) { _, on in SwingUploadConsent.isOn = on }
                    }
                    LabeledContent {
                        Text("워치 앱 메뉴에서 설정")
                            .foregroundStyle(Theme.secondary)
                    } label: {
                        Label("스윙 데이터 수집", systemImage: "applewatch")
                    }
                } header: {
                    Text("데이터 전송")
                } footer: {
                    Text("워치에서 '스윙 데이터 수집'을 켜면 손목 움직임이 기록되고, 여기서 전송을 켜면 개발자에게 자동으로 보내 자동 타수 제안을 개선해요. 위치 좌표·실명은 보내지 않아요.")
                }

                // 백업
                Section {
                    LabeledContent {
                        Text(BackupStatus.current.text)
                            .foregroundStyle(BackupStatus.current.isOn ? Theme.green : Theme.secondary)
                    } label: {
                        Label("iCloud 백업", systemImage: "icloud")
                    }
                } header: {
                    Text("백업")
                } footer: {
                    Text("라운드 기록은 내 iCloud에 자동으로 백업돼요. 휴대폰을 바꿔도 같은 Apple ID로 로그인하면 기록이 돌아와요. 닉네임·그린 위치·설정은 기기에만 저장돼요.")
                }

                // 안내 · 튜토리얼
                Section {
                    Button {
                        showTour = true
                    } label: {
                        Label("Virdie 소개 다시 보기", systemImage: "play.rectangle")
                    }
                    Toggle(isOn: $guidesEnabled) {
                        Label("처음 사용 안내 표시", systemImage: "lightbulb")
                    }
                    .tint(Theme.green)
                    Button {
                        FirstTip.resetAll()
                        SpotlightStore.resetAll()
                        guidesEnabled = true
                        resetDone = true
                    } label: {
                        Label("안내를 처음부터 다시 보기", systemImage: "arrow.counterclockwise")
                    }
                } header: {
                    Text("안내 · 튜토리얼")
                } footer: {
                    Text("기능별 안내는 각각 한 번만 나와요. 끄면 화면 강조와 팁 카드가 더 이상 나오지 않아요. 기능 옆 ? 버튼은 언제든 쓸 수 있어요.")
                }

                // 정보
                Section("정보") {
                    Link(destination: AppLinks.privacyPolicy) {
                        Label("개인정보처리방침", systemImage: "hand.raised")
                    }
                    Link(destination: AppLinks.support) {
                        Label("문의하기", systemImage: "envelope")
                    }
                    LabeledContent {
                        Text(version).foregroundStyle(Theme.secondary)
                    } label: {
                        Label("버전", systemImage: "info.circle")
                    }
                }
            }
            .tint(Theme.green)
            .navigationTitle("설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }.fontWeight(.bold)
                }
            }
            .alert("안내를 다시 보여 드릴게요", isPresented: $resetDone) {
                Button("확인", role: .cancel) {}
            } message: {
                Text("각 화면을 처음 열 때처럼 안내가 한 번씩 다시 나와요.")
            }
            .fullScreenCover(isPresented: $showTour) {
                // 소개만 다시 보고, 기능별 안내는 다시 켜지 않음 (매번 나오지 않도록)
                FeatureTourView { showTour = false }
            }
        }
    }
}

/// iCloud 백업 상태 (설정·상태 줄 공통)
struct BackupStatus {
    let isOn: Bool
    let text: String

    static var current: BackupStatus {
        if FileManager.default.ubiquityIdentityToken == nil {
            return BackupStatus(isOn: false, text: "꺼짐 · iCloud 로그인 필요")
        }
        return SharedStore.isCloudSyncEnabled
            ? BackupStatus(isOn: true, text: "켜짐")
            : BackupStatus(isOn: false, text: "꺼짐 · 기기에만 저장")
    }
}

#Preview {
    SettingsView()
}
