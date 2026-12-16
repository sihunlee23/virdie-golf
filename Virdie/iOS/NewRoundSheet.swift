//
//  NewRoundSheet.swift
//  Virdie iOS 앱 타깃 — 새 라운드 설정
//

import SwiftData
import SwiftUI

/// 새 라운드를 어떻게 기록할지
enum StartMode {
    case solo       // 혼자 기록 (Virdie가 없는 일행 타수까지 내가 기록)
    case together   // 같이 기록하기 (초대코드 → 일행이 각자 자기 앱으로 기록)
}

struct NewRoundSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    /// "초대코드로 참가하기"를 눌렀을 때 (홈에서 참가 화면을 띄움)
    var onJoin: (() -> Void)? = nil
    /// 먼저 기록 방식을 고르고 → 라운드 설정 화면
    @State private var mode: StartMode?

    @State private var courseName = ""
    @State private var courseHandicap = 0
    @State private var format: ScoringFormat = .stroke
    @State private var pars: [Int] = CourseTemplate.defaultPars
    @State private var myName = "나"
    /// 마지막으로 쓴 닉네임 (다음 라운드·참가 화면에 자동으로 채움)
    @AppStorage("virdie.myName") private var savedName = ""
    @State private var companionNames: [String] = []
    @State private var shareGame = false
    @State private var isStarting = false
    @State private var errorText: String?
    /// 같이 치기 게임을 만든 뒤에는 이 시트가 초대코드 화면으로 바뀜
    @State private var invitedRound: Round?
    /// 골프장 DB에서 고른 골프장과 전반/후반 9홀 코스
    @State private var club: GolfClub?
    @State private var frontNine = 0
    @State private var backNine = 1
    @State private var saveAsMine = true

    var body: some View {
        if let invitedRound {
            InviteSheet(round: invitedRound)
        } else if mode == nil {
            modeChooser
        } else {
            form
        }
    }

    // MARK: 1단계: 기록 방식 고르기

    private var modeChooser: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("어떻게 기록할까요?")
                        .font(.system(size: 28, weight: .heavy))
                        .foregroundStyle(Theme.ink)
                        .padding(.top, 4)

                    modeCard(
                        icon: "person.fill",
                        title: "혼자 기록",
                        subtitle: "나 혼자, 또는 일행 타수까지 내가 대신 기록해요",
                        points: ["Virdie 앱이 없는 일행도 내 휴대폰에서 함께 기록",
                                 "인터넷이 약한 곳에서도 문제없어요"],
                        tint: Theme.green,
                        enabled: true
                    ) { choose(.solo) }

                    modeCard(
                        icon: "person.2.fill",
                        title: "같이 기록하기",
                        subtitle: "초대코드로 Virdie가 있는 일행과 각자 기록해요",
                        points: ["일행이 자기 휴대폰으로 직접 타수를 입력",
                                 "모두의 스코어가 실시간으로 보여요",
                                 "공정하게: 다른 사람의 타수는 고칠 수 없어요"],
                        tint: Theme.birdie,
                        enabled: FirebaseSync.isAvailable
                    ) { choose(.together) }

                    if !FirebaseSync.isAvailable {
                        Label("서버 연결 준비 중이라 지금은 같이 기록하기를 쓸 수 없어요", systemImage: "wifi.slash")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }

                    if let onJoin {
                        Button {
                            onJoin()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "qrcode.viewfinder")
                                    .font(.system(size: 20, weight: .semibold))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("초대코드를 받았나요?")
                                        .font(.system(size: 16, weight: .semibold))
                                    Text("일행이 만든 라운드에 코드로 참가하기")
                                        .font(.footnote)
                                        .foregroundStyle(Theme.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(Theme.secondary)
                            }
                            .foregroundStyle(Theme.ink)
                            .padding(16)
                            .background(Theme.control.opacity(0.6),
                                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(PressScaleStyle())
                        .padding(.top, 4)
                    }
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
            .background(Theme.background)
            .navigationTitle("새 라운드")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }.tint(Theme.green)
                }
            }
        }
    }

    private func modeCard(icon: String, title: String, subtitle: String, points: [String],
                          tint: Color, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: icon)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 50, height: 50)
                        .background(tint, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.system(size: 21, weight: .heavy))
                            .foregroundStyle(Theme.ink)
                        Text(subtitle)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.secondary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(points, id: \.self) { point in
                        Label(point, systemImage: "checkmark")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.ink)
                    }
                }
                .padding(.leading, 62)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .virdieCard(padding: 18)
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(tint.opacity(0.35), lineWidth: 1.5))
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }

    private func choose(_ newMode: StartMode) {
        shareGame = newMode == .together
        withAnimation(.snappy) { mode = newMode }
    }

    /// 설정 화면 맨 위: 고른 기록 방식 + 바꾸기
    private var modeBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: shareGame ? "person.2.fill" : "person.fill")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(shareGame ? Theme.birdie : Theme.green, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(shareGame ? "같이 기록하기" : "혼자 기록")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text(shareGame ? "시작하면 초대코드가 만들어져요" : "일행 이름을 넣으면 내가 같이 기록해요")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button("바꾸기") { withAnimation(.snappy) { mode = nil } }
                .font(.subheadline.weight(.semibold))
                .tint(Theme.green)
        }
        .virdieCard(padding: 14)
    }

    private var form: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    modeBanner

                    CourseSelectCard(
                        courseName: $courseName,
                        club: $club,
                        frontNine: $frontNine,
                        backNine: $backNine,
                        saveAsMine: $saveAsMine,
                        onLayoutChange: applyLayout
                    )

                    ParInputCard(pars: $pars)

                    CompanionNamesCard(myName: $myName, names: $companionNames, isSharing: shareGame)

                    if shareGame { shareCard }

                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 2) {
                                sectionTitle("코스 핸디캡")
                                HelpButton("코스 핸디캡", "이 코스에서 내 실력만큼 받는 타수예요. 핸디를 반영하는 점수 방식과 핸디캡 인덱스 계산(홀별 최대 타수 제한)에 쓰여요. 모르면 0으로 두셔도 타수 기록에는 문제없어요.")
                            }
                            Text("모르면 0으로 두세요")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        CapsuleStepper(value: courseHandicap, range: -10...54) { courseHandicap = $0 }
                    }
                    .virdieCard(padding: 18)

                    VStack(alignment: .leading, spacing: 12) {
                        sectionTitle("계산 방식")
                        PillSegment(
                            options: [
                                PillOption(value: ScoringFormat.stroke, label: "스트로크"),
                                PillOption(value: ScoringFormat.stableford, label: "스테이블포드"),
                                PillOption(value: ScoringFormat.modifiedStableford, label: "변형"),
                            ],
                            selection: format,
                            allowsDeselect: false
                        ) { newValue in
                            if let newValue { format = newValue }
                        }
                        Text(formatDescription)
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                    .virdieCard(padding: 18)

                    Label("홀 핸디캡과 거리는 라운드 중 ✏️ 버튼이나 라운드 정보 화면에서 고칠 수 있어요.", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .padding(.horizontal, 4)
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) {
                Button(action: start) {
                    Label(isStarting ? "게임 만드는 중…" : (shareGame ? "라운드 시작 + 초대코드 만들기" : "라운드 시작"),
                          systemImage: shareGame ? "person.2.fill" : "flag.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Theme.green, in: Capsule())
                        .shadow(color: Theme.green.opacity(0.3), radius: 12, y: 6)
                }
                .buttonStyle(PressScaleStyle())
                .disabled(isStarting)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .onAppear { if !savedName.isEmpty { myName = savedName } }
            .navigationTitle("새 라운드")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }.tint(Theme.green)
                }
            }
        }
    }

    private var formatDescription: String {
        switch format {
        case .stroke: return "친 타수를 모두 더합니다. 가장 일반적인 방식이에요."
        case .stableford: return "홀마다 점수를 매깁니다. 파 2점, 버디 3점, 더블 보기 이상 0점."
        case .modifiedStableford: return "버디 2점, 이글 5점, 보기 −1점, 더블 보기 이상 −3점."
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.ink)
    }

    // MARK: 같이 치기 옵션

    private var shareCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Virdie가 있는 일행은 초대코드로")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text("라운드를 시작하면 초대코드가 나와요. 일행이 Virdie 앱에서 '초대코드로 참가'에 입력하면 각자 기록하고 서로의 스코어가 실시간으로 보여요. 위의 '함께 치는 사람'에는 앱이 없는 일행만 넣어 주세요.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
            } icon: {
                Image(systemName: "qrcode")
                    .foregroundStyle(Theme.birdie)
            }
            if !FirebaseSync.isAvailable {
                Label("서버 연결 준비 중이에요", systemImage: "wifi.slash")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.birdieText)
            }
        }
        .virdieCard(padding: 18)
    }

    /// 고른 골프장의 전반/후반 코스로 이름과 파를 채움
    private func applyLayout() {
        guard let club, let layout = club.layout(front: frontNine, back: backNine) else { return }
        withAnimation(.snappy) {
            pars = layout.pars
            courseName = layout.courseName
        }
    }

    private func start() {
        let name = courseName.trimmingCharacters(in: .whitespacesAndNewlines)
        let layout = club?.layout(front: frontNine, back: backNine)
        guard let round = try? RoundRepository.startQuickRound(
            in: context,
            name: name.isEmpty ? "빠른 라운드" : name,
            courseHandicap: courseHandicap,
            format: format,
            pars: pars,
            strokeIndexes: layout?.strokeIndexes,
            distances: layout?.distances
        ) else { dismiss(); return }

        // 홀마다 코스 키를 달고, 이전에 학습한 그린 위치가 있으면 채움 (그린까지 거리 표시용)
        GreenMemory.prepare(
            round,
            keys: GreenMemory.courseKeys(club: club, front: frontNine, back: backNine, courseName: name),
            in: context
        )

        // DB에 없는 골프장이면 입력한 파를 "내 코스"로 저장
        if club == nil, saveAsMine, !name.isEmpty {
            CourseCatalog.shared.saveMine(name: name, pars: pars, location: CourseLocator.shared.lastLocation)
        }

        let me = myName.trimmingCharacters(in: .whitespaces)
        round.myName = me.isEmpty ? "나" : me
        if !me.isEmpty && me != "나" { savedName = me }
        for companionName in companionNames {
            let trimmed = companionName.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { round.addCompanion(named: trimmed) }
        }
        RoundSync.commit(round, in: context)
        // 애플워치가 있으면 워치 앱을 깨워 골프 운동(배터리 절약 GPS) 시작
        WatchLauncher.startGolfWorkoutOnWatch()

        guard shareGame else { dismiss(); return }
        isStarting = true
        errorText = nil
        Task {
            do {
                _ = try await FirebaseSync.shared.createGame(for: round)
                invitedRound = round
            } catch {
                // 라운드는 이미 시작됐으니, 혼자 기록으로 계속할 수 있음
                errorText = "초대코드를 만들지 못했어요. 인터넷 연결을 확인해 주세요. 라운드는 혼자 기록으로 시작됐어요."
            }
            isStarting = false
        }
    }
}

/// 18홀 파 입력 — 칸을 누를 때마다 파 3 → 4 → 5 → 6 → 3 순서로 바뀜
struct ParInputCard: View {
    @Binding var pars: [Int]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("홀별 파")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text("파 \(pars.reduce(0, +))")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.green)
                    .contentTransition(.numericText(value: Double(pars.reduce(0, +))))
            }
            Text("칸을 누르면 파 3 → 4 → 5 → 6 순서로 바뀌어요")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)

            nineRow(title: "전반", range: 0..<9)
            nineRow(title: "후반", range: 9..<18)

            HStack(spacing: 8) {
                presetButton("파 72 기본") { pars = CourseTemplate.defaultPars }
                presetButton("모두 파 4") { pars = Array(repeating: 4, count: 18) }
                Spacer()
            }
        }
        .virdieCard(padding: 18)
        .sensoryFeedback(.selection, trigger: pars)
    }

    private func nineRow(title: String, range: Range<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                Spacer()
                Text("\(pars[range].reduce(0, +))")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.ink)
            }
            HStack(spacing: 4) {
                ForEach(Array(range), id: \.self) { index in
                    Button {
                        withAnimation(.snappy) {
                            pars[index] = pars[index] >= 6 ? 3 : pars[index] + 1
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Text("\(index + 1)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                            Text("\(pars[index])")
                                .font(.system(size: 18, weight: .heavy, design: .rounded))
                                .foregroundStyle(pars[index] == 4 ? Theme.ink : Theme.green)
                                .contentTransition(.numericText(value: Double(pars[index])))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(pars[index] == 4 ? Theme.control.opacity(0.6) : Theme.greenSoft,
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityLabel("\(index + 1)번 홀 파 \(pars[index])")
                }
            }
        }
    }

    private func presetButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.green)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Theme.greenSoft, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

#Preview("새 라운드") {
    NewRoundSheet()
        .modelContainer(SharedStore.preview)
}
