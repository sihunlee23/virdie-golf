//
//  VirdieWatchApp.swift
//  Virdie Watch App 타깃 (watchOS 10+)
//
//  - 탭(+/−), 디지털 크라운, 더블 탭(watchOS 11+, 지원 기종)으로 타수 입력
//  - 퍼트/벌타: 양옆 − / + 버튼 (+1이면 타수도 +1, −1이면 타수도 −1) — 아이폰과 동일
//  - 홀 이동은 아래 버튼(◀ / 다음 홀 →)으로만. 옆으로 밀면 거리측정 → 메뉴(요약·종료·설정)
//  - 입력할 때마다 WatchSync로 아이폰에 전송
//
//  - 그린까지 거리(학습된 그린이 있을 때), +를 누른 순간의 위치를 샷 위치로 기록
//
//  이 타깃에 체크할 Shared 파일: Models, ScoringEngine, SharedStore, WatchSync, RoundHooks, ShotLocator
//  (ScoreIntents, RoundActivityAttributes는 체크하지 마세요)
//

import HealthKit
import MapKit
import SwiftData
import SwiftUI
import WatchKit

// MARK: - 워치 전용 색 (워치는 항상 어두운 배경)

enum WatchTheme {
    static let green  = Color(red: 0x2B / 255, green: 0xB8 / 255, blue: 0x66 / 255)
    static let birdie = Color(red: 0xFF / 255, green: 0x8A / 255, blue: 0x4C / 255)
    static let penalty = Color(red: 0xFF / 255, green: 0x6B / 255, blue: 0x6B / 255)
    static let control = Color.white.opacity(0.16)
}

// MARK: - 앱

/// 아이폰에서 라운드를 시작하면 워치 앱을 깨워 골프 운동을 시작 (HKHealthStore.startWatchApp)
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in WorkoutManager.shared.start(with: workoutConfiguration) }
    }
}

@main
struct VirdieWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate

    init() {
        WatchSync.shared.start(container: SharedStore.container)
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
        }
        .modelContainer(SharedStore.container)
    }
}

struct WatchRootView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Round> { !$0.isFinished && !$0.isPaused },
           sort: \Round.date, order: .reverse)
    private var activeRounds: [Round]

    var body: some View {
        if let round = activeRounds.first {
            WatchRoundView(round: round)
        } else {
            WatchEmptyView()
        }
    }
}

struct WatchEmptyView: View {
    @Environment(\.modelContext) private var context

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                // 워드마크 로고 (워치는 항상 검은 배경 → 흰 글씨)
                Image("VirdieWordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 36)
                    .accessibilityLabel("Virdie")
                Text("아이폰에서 라운드를 시작하면\n워치 앱이 자동으로 열려요\n(워치를 차고 잠금을 푼 상태)")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                DataCollectionToggle()
                Button {
                    if let round = try? RoundRepository.startQuickRound(in: context) {
                        try? context.save()
                        WatchSync.shared.send(round)
                    }
                } label: {
                    Label("워치에서 시작", systemImage: "figure.golf")
                }
                .tint(WatchTheme.green)
            }
        }
    }
}

// MARK: - 라운드 (홀별 페이지)

struct WatchRoundView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var round: Round
    /// 옆으로 미는 페이지: 홀 기록 → 거리측정 → 메뉴
    @State private var page: WatchPage = .hole
    /// 마지막 홀에서 "라운드 요약"을 누르면 메뉴를 시트로 띄움
    @State private var showSummary = false
    /// 처음 라운드를 열면 조작 안내 (한 번만)
    @AppStorage("virdie.tip.watchRound") private var introDone = false
    private var recorder: MotionRecorder { .shared }

    enum WatchPage: Hashable { case hole, distance, menu }

    var body: some View {
        let holes = round.sortedHoles
        let index = round.currentHoleIndex
        TabView(selection: $page) {
            Group {
                if let hole = round.currentHole {
                    WatchHoleView(round: round, hole: hole,
                                  isFirst: index == 0, isLast: index >= holes.count - 1,
                                  onPrevious: { move(by: -1) },
                                  onNext: {
                                      MotionRecorder.shared.mark("next", hole: hole.number)
                                      if index >= holes.count - 1 {
                                          showSummary = true
                                      } else {
                                          move(by: 1)
                                      }
                                  })
                    .id(hole.number)   // 홀이 바뀌면 크라운 위치 등 화면 상태를 새로 시작
                } else {
                    Text("홀 정보가 없어요")
                }
            }
            .tag(WatchPage.hole)

            WatchDistanceView(round: round)
                .tag(WatchPage.distance)

            WatchSummaryView(round: round)
                .tag(WatchPage.menu)
        }
        // 가로 페이지: 디지털 크라운은 페이지 전환이 아니라 타수 입력에 사용
        .tabViewStyle(.page)
        // 라운드 중에는 골프 운동 세션 → 손목을 내려도 앱 유지 (GPS는 화면이 켜졌을 때만)
        .onAppear {
            ShotLocator.shared.start()
            WorkoutManager.shared.start()
            MotionRecorder.shared.start(round: round)   // 스윙 데이터 수집 (설정에서 켠 경우)
        }
        // 라운드를 마치거나 중간 저장하면 이 화면이 사라짐 → 운동·GPS·데이터 수집 종료
        .onDisappear {
            MotionRecorder.shared.stop()
            WorkoutManager.shared.end()
        }
        .onChange(of: scenePhase) { _, phase in
            ShotLocator.shared.sceneChanged(isActive: phase == .active)
        }
        .sheet(isPresented: $showSummary) {
            WatchSummaryView(round: round)
        }
        // 처음 한 번: 조작 안내
        .overlay {
            if !introDone {
                WatchIntroTip { withAnimation { introDone = true } }
                    .transition(.opacity)
            }
        }
        // 스윙 감지 제안 ("+1타?")
        .overlay {
            if let suggestion = recorder.suggestion {
                SwingSuggestionView(suggestion: suggestion,
                                    onAccept: { recorder.acceptSuggestion() },
                                    onDismiss: { recorder.dismissSuggestion() })
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: recorder.suggestion)
    }

    private func move(by delta: Int) {
        let before = round.currentHoleIndex
        round.moveHole(by: delta)
        guard round.currentHoleIndex != before else { return }
        WatchSync.shared.send(round)
    }
}

/// 스윙을 감지했을 때 뜨는 확인 화면. 8초 뒤 저절로 사라짐
struct SwingSuggestionView: View {
    let suggestion: SwingSuggestion
    let onAccept: () -> Void
    let onDismiss: () -> Void
    /// 처음 3번은 설명을 함께 보여 줌
    @AppStorage("virdie.tip.suggestCount") private var shownCount = 0
    @State private var explain = false

    var body: some View {
        VStack(spacing: 6) {
            if explain {
                Text("움직임을 감지했어요\n맞으면 위 버튼, 아니면 '아니요'")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("\(suggestion.kind == .putt ? "퍼트" : "스윙") 감지 · \(suggestion.hole)H")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.secondary)
            Button(action: onAccept) {
                VStack(spacing: 0) {
                    Text(suggestion.kind == .putt ? "+1 퍼트" : "+1타")
                        .font(.system(size: suggestion.kind == .putt ? 30 : 34, weight: .heavy, design: .rounded))
                    Text("\(suggestion.strokesBefore) → \(suggestion.strokesBefore + 1)타")
                        .font(.system(size: 12, weight: .semibold))
                        .opacity(0.85)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(WatchTheme.green, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
            Button("아니요", action: onDismiss)
                .font(.system(size: 14, weight: .semibold))
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .padding(.top, 2)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.92))
        .onAppear {
            explain = shownCount < 3
            shownCount += 1
        }
    }
}

/// 워치에서 처음 라운드를 열었을 때 한 번 보여 주는 조작 안내
struct WatchIntroTip: View {
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("이렇게 써요")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(WatchTheme.green)
                row("plus.circle.fill", "치기 직전에 + 를 눌러요")
                row("waveform.path", "스윙·퍼트하면 진동과 함께 +1을 물어봐요")
                row("arrow.right.circle.fill", "홀 이동은 아래 '다음 홀' 버튼")
                row("hand.draw.fill", "옆으로 밀면 거리측정 → 메뉴")
                Button("시작하기", action: onClose)
                    .font(.system(size: 16, weight: .bold))
                    .tint(WatchTheme.green)
                    .padding(.top, 4)
            }
            .padding(.horizontal, 4)
        }
        .background(.black.opacity(0.95))
    }

    private func row(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(WatchTheme.green)
                .frame(width: 18)
            Text(text)
                .font(.system(size: 15, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct WatchHoleView: View {
    let round: Round
    @Bindable var hole: HoleScore
    let isFirst: Bool
    let isLast: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    @State private var crownValue: Double = 0
    @State private var showMap = false

    var body: some View {
        let diff = hole.strokes - hole.par

        VStack(spacing: 3) {
            // 홀 정보 + 그린까지 거리
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(hole.number)H")
                    .font(.system(size: 15, weight: .bold))
                Text("파\(hole.par)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 2)
                // 누르면 홀 지도
                Button { showMap = true } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("그린")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(greenDistance.map { (ShotLocator.shared.isStale ? "≈" : "") + "\($0)m" } ?? "–")
                            .font(.system(size: 17, weight: .heavy, design: .rounded))
                            .foregroundStyle(greenDistance == nil || ShotLocator.shared.isStale ? .secondary : WatchTheme.green)
                            .monospacedDigit()
                    }
                }
                .buttonStyle(.plain)
            }

            // − 타수 +
            HStack(spacing: 0) {
                circleButton("minus", fill: WatchTheme.control, size: 32) { change(-1) }
                    .disabled(hole.strokes == 0)
                    .opacity(hole.strokes == 0 ? 0.4 : 1)
                Spacer(minLength: 0)
                Text(hole.strokes > 0 ? "\(hole.strokes)" : "–")
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(hole.strokes)))
                    .focusable()
                    .digitalCrownRotation($crownValue, from: 0, through: Double(Round.maxStrokesPerHole),
                                          by: 1, sensitivity: .low, isContinuous: false,
                                          isHapticFeedbackEnabled: true)
                Spacer(minLength: 0)
                circleButton("plus", fill: WatchTheme.green, size: 36) { change(1) }
                    .handGestureShortcutIfAvailable()
            }

            HStack(spacing: 4) {
                if hole.strokes > 0 {
                    Text(hole.termLabel)
                        .foregroundStyle(diff < 0 ? WatchTheme.birdie : (diff == 0 ? WatchTheme.green : .primary))
                    Spacer(minLength: 2)
                    if let last = hole.lastShotDistance {
                        Text("직전 \(last)m")
                            .foregroundStyle(WatchTheme.green)
                    } else {
                        // 라운드 경과 시간
                        Text(round.date, style: .timer)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("치기 직전에 + 를 눌러요")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 13, weight: .heavy))
            .lineLimit(1)

            // 퍼트 · 벌타 (양옆 − / +)
            HStack(spacing: 4) {
                WatchRecordPill(title: "퍼트", count: hole.putts, tint: WatchTheme.green,
                                onAdd: { recordPutt(1) }, onRemove: { recordPutt(-1) })
                WatchRecordPill(title: "벌타", count: hole.penalties, tint: WatchTheme.penalty,
                                onAdd: { recordPenalty(1) }, onRemove: { recordPenalty(-1) })
            }

            // 이전 홀 · 다음 홀 (마지막 홀이면 요약)
            HStack(spacing: 4) {
                Button(action: onPrevious) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 24)
                        .background(WatchTheme.control, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isFirst)
                .opacity(isFirst ? 0.35 : 1)
                .accessibilityLabel("이전 홀")

                Button(action: onNext) {
                    HStack(spacing: 4) {
                        Text(isLast ? "라운드 요약" : "다음 홀")
                            .font(.system(size: 13, weight: .bold))
                        Image(systemName: isLast ? "flag.checkered" : "arrow.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .background(isLast ? Color.white.opacity(0.3) : WatchTheme.green, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 2)
        .onAppear { crownValue = Double(hole.strokes) }
        .onChange(of: crownValue) { _, newValue in
            let target = Int(newValue.rounded())
            if target != hole.strokes { change(target - hole.strokes, fromCrown: true) }
        }
        .onChange(of: hole.strokes) { _, newValue in
            // 아이폰에서 바뀐 값이 들어오면 크라운 위치도 맞춤
            if Int(crownValue.rounded()) != newValue { crownValue = Double(newValue) }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: hole.strokes)
        .sheet(isPresented: $showMap) {
            WatchCourseMapView(hole: hole)
        }
    }

    /// 최신 위치로 계산, 없으면 5분 안의 마지막 위치로 (손목을 막 들었을 때 '–' 대신 바로 보이게)
    private var greenDistance: Int? {
        ShotLocator.shared.distance(to: hole.greenPoint) ?? ShotLocator.shared.lastKnownDistance(to: hole.greenPoint)
    }

    /// + 를 누른 순간의 위치를 샷 위치로 기록
    private func stampShot(isPutt: Bool) {
        let hole = self.hole, round = self.round
        ShotLocator.shared.stamp { point in
            hole.addShot(point, isPutt: isPutt)
            WatchSync.shared.send(round)
        }
    }

    private func circleButton(_ name: String, fill: Color, size: CGFloat,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(fill, in: Circle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 기록 (아이폰 Round.recordPutt/recordPenalty와 같은 규칙)

    private func change(_ delta: Int, fromCrown: Bool = false) {
        let before = hole.strokes
        hole.strokes = min(max(hole.strokes + delta, 0), Round.maxStrokesPerHole)
        hole.putts = min(hole.putts, hole.strokes)
        hole.penalties = min(hole.penalties, max(hole.strokes - hole.putts, 0))
        hole.trimShots()
        touch()
        if hole.strokes != before {
            MotionRecorder.shared.mark(hole.strokes > before ? "stroke+" : "stroke-", hole: hole.number,
                                       source: fromCrown ? "crown" : "button")
        }
        // 크라운을 한 번에 여러 칸 돌린 경우는 위치를 기록하지 않음 (실수 방지)
        if hole.strokes == before + 1 { stampShot(isPutt: false) }
        if !fromCrown { crownValue = Double(hole.strokes) }
    }

    private func recordPutt(_ delta: Int) {
        if delta > 0, hole.strokes < Round.maxStrokesPerHole {
            hole.putts += 1; hole.strokes += 1
        } else if delta < 0, hole.putts > 0 {
            hole.putts -= 1; hole.strokes = max(hole.strokes - 1, 0)
            hole.trimShots()
        } else { return }
        touch()
        crownValue = Double(hole.strokes)
        MotionRecorder.shared.mark(delta > 0 ? "putt+" : "putt-", hole: hole.number)
        if delta > 0 { stampShot(isPutt: true) }
    }

    private func recordPenalty(_ delta: Int) {
        if delta > 0, hole.strokes < Round.maxStrokesPerHole {
            hole.penalties += 1; hole.strokes += 1
        } else if delta < 0, hole.penalties > 0 {
            hole.penalties -= 1; hole.strokes = max(hole.strokes - 1, 0)
            hole.trimShots()
        } else { return }
        touch()
        crownValue = Double(hole.strokes)
        MotionRecorder.shared.mark(delta > 0 ? "penalty+" : "penalty-", hole: hole.number)
    }

    private func touch() {
        hole.updatedAt = .now
        WatchSync.shared.send(round)
    }
}

/// 퍼트/벌타 캡슐. 탭 = +1, 길게 누르기 = -1
struct WatchRecordPill: View {
    let title: String
    let count: Int
    let tint: Color
    let onAdd: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            step("minus", filled: false, action: onRemove)
                .disabled(count == 0)
                .opacity(count == 0 ? 0.35 : 1)
                .accessibilityLabel("\(title) 1 줄이기")
            VStack(spacing: -2) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                Text("\(count)")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(count > 0 ? tint : .white)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title) \(count)")
            step("plus", filled: true, action: onAdd)
                .accessibilityLabel("\(title) 1 추가")
        }
        .frame(height: 32)
        .background(count > 0 ? tint.opacity(0.22) : WatchTheme.control, in: Capsule())
        .sensoryFeedback(.selection, trigger: count)
    }

    private func step(_ name: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 10, weight: .heavy))
                .foregroundStyle(filled ? .white : tint)
                .frame(width: 22, height: 22)
                .background(filled ? tint : tint.opacity(0.25), in: Circle())
                .frame(width: 28, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 요약 / 종료

struct WatchSummaryView: View {
    @Environment(\.modelContext) private var context
    let round: Round
    @State private var confirmDiscard = false
    private var workout: WorkoutManager { .shared }

    var body: some View {
        let stats = round.stats
        let holes = round.sortedHoles
        let front = holes.prefix(9).reduce(0) { $0 + $1.strokes }
        let back = holes.dropFirst(9).reduce(0) { $0 + $1.strokes }

        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("라운드 요약")
                    .font(.headline)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(stats.totalStrokes)")
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                    Text(ScoringEngine.toParText(stats.toPar))
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundStyle(stats.toPar < 0 ? WatchTheme.birdie : WatchTheme.green)
                }
                Text(back > 0 ? "전반 \(front) · 후반 \(back)" : "전반 \(front)")
                    .font(.footnote)
                Text("\(stats.holesPlayed)홀 · 퍼트 \(stats.totalPutts) · 벌타 \(stats.penalties)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack(spacing: 8) {
                    Label {
                        Text(round.date, style: .timer).monospacedDigit()
                    } icon: {
                        Image(systemName: "stopwatch")
                    }
                    if workout.isRunning {
                        Label("\(Int(workout.activeCalories))kcal", systemImage: "flame.fill")
                            .foregroundStyle(.orange)
                    }
                }
                .font(.footnote)

                Button {
                    round.finish()
                    try? context.save()
                    WatchSync.shared.send(round)
                    MotionRecorder.shared.stop()
                    WorkoutManager.shared.end()
                } label: {
                    Label("라운드 완료", systemImage: "flag.checkered")
                }
                .tint(WatchTheme.green)
                .padding(.top, 4)

                Button {
                    round.pause()
                    try? context.save()
                    WatchSync.shared.send(round)
                    MotionRecorder.shared.stop()
                    WorkoutManager.shared.end()
                } label: {
                    Label("중간 저장", systemImage: "pause.fill")
                }

                Button(role: .destructive) {
                    confirmDiscard = true
                } label: {
                    Label("저장하지 않고 종료", systemImage: "trash")
                }

                DataCollectionToggle()
                    .padding(.top, 6)
            }
        }
        .confirmationDialog("저장하지 않고 종료할까요?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("기록 삭제하고 종료", role: .destructive) {
                WatchSync.shared.discard(round, in: context)
            }
            Button("계속 기록", role: .cancel) {}
        } message: {
            Text("이 라운드 스코어와 운동 기록이 아이폰에서도 지워지고, 되돌릴 수 없어요.")
        }
    }
}

// MARK: - 거리측정

/// 홀 화면에서 옆으로 밀면 나오는 거리 화면. 그린까지 거리를 크게 보여 줌
/// (지도는 배터리를 많이 쓰므로 버튼을 눌렀을 때만 열림)
struct WatchDistanceView: View {
    let round: Round
    @State private var showMap = false
    @State private var confirmGreen = false
    private var locator: ShotLocator { .shared }

    var body: some View {
        if let hole = round.currentHole {
            let green = hole.greenPoint
            // 최신 위치가 없으면 5분 안의 마지막 위치로 먼저 보여 주고(회색), 새 위치가 오면 바로 갱신
            let meters = locator.distance(to: green) ?? locator.lastKnownDistance(to: green)
            let stale = locator.isStale
            VStack(spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(hole.number)H")
                        .font(.system(size: 15, weight: .bold))
                    Text("파\(hole.par)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 2)
                    if let length = hole.distance {
                        Text("\(length)m")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 0)
                Text("그린까지")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(meters.map { (stale ? "≈" : "") + "\($0)" } ?? "–")
                        .font(.system(size: 56, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(meters == nil || stale ? .secondary : WatchTheme.green)
                        .contentTransition(.numericText())
                    if meters != nil {
                        Text("m")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(WatchTheme.green)
                    }
                }
                // 그린 앞·뒤 (가운데 ±12m 추정)
                if !stale, let fb = locator.frontBack(to: green) {
                    Text("앞 \(fb.front) · 뒤 \(fb.back)")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Text(statusText(green: green, meters: meters))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Spacer(minLength: 0)

                HStack(spacing: 4) {
                    Button { showMap = true } label: {
                        Label("지도", systemImage: "map.fill")
                            .font(.system(size: 13, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(WatchTheme.control, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button { confirmGreen = true } label: {
                        Label("여기가 그린", systemImage: "flag.fill")
                            .font(.system(size: 13, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 28)
                            .background(WatchTheme.birdie.opacity(0.35), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(locator.currentPoint == nil)
                }
            }
            .padding(.horizontal, 2)
            .sheet(isPresented: $showMap) {
                WatchCourseMapView(hole: hole)
            }
            .confirmationDialog("지금 서 있는 곳을 \(hole.number)번 홀 그린으로 정할까요?",
                                isPresented: $confirmGreen, titleVisibility: .visible) {
                Button("그린으로 지정") { setGreenHere(hole) }
                Button("취소", role: .cancel) {}
            }
        }
    }

    private func statusText(green: GeoPoint?, meters: Int?) -> String {
        if green == nil { return "그린 위치가 없어요 · 아이폰 지도에서 설정하거나 그린에서 '여기가 그린'" }
        if locator.isDenied { return "위치 권한이 꺼져 있어요" }
        if meters == nil { return locator.currentPoint == nil ? "위치 찾는 중…" : "그린과 너무 멀어요" }
        if locator.isStale { return "위치 갱신 중… (마지막 위치 기준)" }
        if let accuracy = locator.latest?.horizontalAccuracy, accuracy > 25 {
            return "GPS 약함 · 오차 약 ±\(Int(accuracy.rounded()))m"
        }
        if let last = round.currentHole?.lastShotDistance { return "직전 샷 \(last)m" }
        if let accuracy = locator.latest?.horizontalAccuracy, accuracy > 0 {
            return "오차 약 ±\(Int(accuracy.rounded()))m"
        }
        return " "
    }

    /// 지금 위치를 이 홀의 그린으로 (아이폰에도 전송 → 다음 라운드부터 이 골프장에서 사용)
    private func setGreenHere(_ hole: HoleScore) {
        guard let here = locator.currentPoint else { return }
        hole.greenLat = here.lat
        hole.greenLon = here.lon
        if hole.puttLat == nil {
            hole.puttLat = here.lat
            hole.puttLon = here.lon
        }
        hole.updatedAt = .now
        WatchSync.shared.send(round)
        WKInterfaceDevice.current().play(.success)
    }
}

/// 스윙 데이터 수집 켜기/끄기 (오토 샷 트래킹 개발용)
struct DataCollectionToggle: View {
    private var recorder: MotionRecorder { .shared }

    var body: some View {
        Group { content }
    }

    @ViewBuilder private var content: some View {
        Toggle(isOn: Binding(get: { recorder.isEnabled }, set: { recorder.isEnabled = $0 })) {
            VStack(alignment: .leading, spacing: 1) {
                Text("스윙 데이터 수집")
                    .font(.footnote.weight(.semibold))
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .tint(WatchTheme.green)
        .onAppear { if !recorder.isRecording { recorder.sendPending() } }

        Toggle(isOn: Binding(get: { recorder.isSuggestEnabled }, set: { recorder.isSuggestEnabled = $0 })) {
            VStack(alignment: .leading, spacing: 1) {
                Text("스윙·퍼트 감지 제안")
                    .font(.footnote.weight(.semibold))
                Text(recorder.isSensing && recorder.isSuggestEnabled
                     ? "이번 라운드 감지 \(recorder.detectedCount)회"
                     : "스윙·퍼트하면 진동과 함께 +1을 물어봐요 (다음 라운드부터 적용)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .tint(WatchTheme.green)

        // 아이폰으로 못 보낸 데이터가 남아 있을 때만 보임
        if recorder.pendingFiles > 0 {
            Button {
                recorder.sendPending()
            } label: {
                Label("아이폰으로 보내기 (\(recorder.pendingFiles))", systemImage: "iphone.and.arrow.forward")
                    .font(.footnote)
            }
        }
    }

    private var statusText: String {
        if recorder.isRecording { return "기록 중 · 표시 \(recorder.eventCount)개" }
        if recorder.pendingFiles > 0 { return "보낼 파일 \(recorder.pendingFiles)개 · 아이폰 앱을 열어 두세요" }
        return "라운드 중 손목 움직임 기록"
    }
}

// MARK: - 홀 지도 (워치)

/// 내 위치·그린·샷 위치를 지도에 표시. 디지털 크라운으로 확대/축소
/// (워치는 상황에 따라 위성 대신 일반 지도로 그려질 수 있음)
struct WatchCourseMapView: View {
    let hole: HoleScore
    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    private var locator: ShotLocator { .shared }

    var body: some View {
        let green = hole.greenPoint
        let shots = hole.shots
        Map(position: $position) {
            UserAnnotation()
            if shots.count >= 2 {
                MapPolyline(coordinates: shots.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
                    .stroke(.white, lineWidth: 2)
            }
            ForEach(Array(shots.enumerated()), id: \.offset) { index, shot in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: shot.lat, longitude: shot.lon)) {
                    Text("\(index + 1)")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.white)
                        .frame(width: 16, height: 16)
                        .background(WatchTheme.green, in: Circle())
                }
            }
            if let green {
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: green.lat, longitude: green.lon)) {
                    Image(systemName: "flag.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(WatchTheme.birdie, in: Circle())
                }
            }
        }
        .mapStyle(.imagery(elevation: .flat))
        .overlay(alignment: .bottom) {
            HStack(spacing: 6) {
                Text("그린")
                    .font(.system(size: 12, weight: .semibold))
                Text(locator.distance(to: green).map { "\($0)m" } ?? "–")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                if let last = hole.lastShotDistance {
                    Text("· 직전 \(last)m")
                        .font(.system(size: 12, weight: .semibold))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.black.opacity(0.6), in: Capsule())
            .padding(.bottom, 4)
        }
        .onAppear {
            if let green, let here = locator.currentPoint {
                let a = MKMapPoint(CLLocationCoordinate2D(latitude: here.lat, longitude: here.lon))
                let b = MKMapPoint(CLLocationCoordinate2D(latitude: green.lat, longitude: green.lon))
                let rect = MKMapRect(x: min(a.x, b.x), y: min(a.y, b.y),
                                     width: abs(a.x - b.x), height: abs(a.y - b.y))
                position = .rect(rect.insetBy(dx: -rect.width * 0.3 - 80, dy: -rect.height * 0.3 - 80))
            }
        }
    }
}

private extension View {
    /// 더블 탭(엄지-검지 두 번) 제스처를 +1타에 연결 — watchOS 11+ 지원 기종에서만 동작
    @ViewBuilder
    func handGestureShortcutIfAvailable() -> some View {
        if #available(watchOS 11.0, *) {
            self.handGestureShortcut(.primaryAction)
        } else {
            self
        }
    }
}

#Preview {
    WatchRootView()
        .modelContainer(SharedStore.preview)
}
