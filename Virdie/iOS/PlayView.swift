//
//  PlayView.swift
//  Virdie iOS 앱 타깃 — "플레이" 탭 (Figma 시안 기준)
//

import SwiftData
import SwiftUI

struct PlayView: View {
    @Query(filter: #Predicate<Round> { !$0.isFinished && !$0.isPaused }, sort: \Round.date, order: .reverse)
    private var activeRounds: [Round]
    @Binding var showNewRound: Bool
    @Binding var showJoin: Bool

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            if let round = activeRounds.first {
                PlayRoundView(round: round)
            } else {
                PlayEmptyView(showNewRound: $showNewRound, showJoin: $showJoin)
            }
        }
    }
}

// MARK: - 화면 높이에 맞춘 크기 비율

/// 기록 화면이 스크롤 없이 한 화면에 들어오도록 화면 높이에 따라 줄이는 비율 (0.72 ~ 1)
private struct PlayScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    var playScale: CGFloat {
        get { self[PlayScaleKey.self] }
        set { self[PlayScaleKey.self] = newValue }
    }
}

// MARK: - 진행 중인 라운드

struct PlayRoundView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var round: Round
    @State private var confirmFinish = false
    @State private var confirmDiscard = false
    @State private var editingHole: HoleScore?
    @State private var showRoundInfo = false
    @State private var showInvite = false
    @State private var mapHole: HoleScore?
    /// 하단 합계 바에 쓸 비율 (화면 높이에서 계산)
    @State private var barScale: CGFloat = 1

    /// 이 높이(pt)면 원래 크기, 더 작으면 비율대로 줄임
    private static let designHeight: CGFloat = 600

    var body: some View {
        GeometryReader { proxy in
            let scale = min(1, max(0.72, proxy.size.height / Self.designHeight))
            content(scale: scale)
                .environment(\.playScale, scale)
                .onChange(of: scale, initial: true) { _, value in barScale = value }
        }
        // 라운드 화면이 보이는 동안만 GPS 사용
        .onAppear { ShotLocator.shared.start() }
        .onDisappear { ShotLocator.shared.stop() }
        .onChange(of: scenePhase) { _, phase in
            ShotLocator.shared.sceneChanged(isActive: phase == .active)
        }
        // 라운드 시작 때 워치 앱이 열렸는지 알려 줌
        .overlay(alignment: .top) {
            WatchLaunchBanner()
                .padding(.horizontal, 16)
                .padding(.top, 4)
        }
        .safeAreaInset(edge: .bottom) {
            TotalBar(round: round) { move(by: $0) }
                .environment(\.playScale, barScale)
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
        }
        .confirmationDialog("라운드를 어떻게 마칠까요?", isPresented: $confirmFinish, titleVisibility: .visible) {
            Button("라운드 완료") {
                round.finish()
                commit()
            }
            Button("중간 저장하고 나가기") {
                round.pause()
                commit()
            }
            Button("저장하지 않고 종료", role: .destructive) {
                confirmDiscard = true
            }
            Button("계속 기록하기", role: .cancel) {}
        } message: {
            Text(finishMessage)
        }
        .alert("기록을 삭제하고 종료할까요?", isPresented: $confirmDiscard) {
            Button("삭제하고 종료", role: .destructive) {
                WatchSync.shared.discard(round, in: context)
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("이 라운드의 스코어가 저장되지 않고 워치에서도 지워져요. 되돌릴 수 없어요.")
        }
        .sheet(item: $editingHole) { hole in
            HoleEditorSheet(round: round, hole: hole, showsScore: false)
        }
        .sheet(isPresented: $showRoundInfo) {
            RoundInfoSheet(round: round)
        }
        .sheet(isPresented: $showInvite) {
            InviteSheet(round: round)
        }
        .fullScreenCover(item: $mapHole) { hole in
            CourseMapView(round: round, hole: hole)
        }
        // 처음 라운드 화면: 주요 버튼 위치를 하이라이트로 알려 줌
        .spotlightTour("playRound", steps: [
            SpotlightStep(id: .plusButton, title: "치기 직전에 +",
                          message: "공 옆에서 치기 직전에 눌러 주세요. 그 자리가 샷 위치로 저장돼 비거리가 계산돼요."),
            SpotlightStep(id: .puttPill, title: "퍼트·벌타",
                          message: "양옆 − / + 로 퍼트와 벌타를 기록해요. 타수에도 같이 반영돼요."),
            SpotlightStep(id: .greenButton, title: "그린까지 거리 · 지도",
                          message: "눌러서 지도를 열면 원하는 곳까지 거리를 재고, 그린 위치(핀)를 찍을 수 있어요."),
            SpotlightStep(id: .nextHole, title: "다음 홀",
                          message: "홀을 마치면 눌러 주세요. 마지막 홀에서는 '라운드 마치기'로 바뀌어요."),
        ])
    }

    private func content(scale: CGFloat) -> some View {
        let holes = round.sortedHoles
        return ScrollView {
            VStack(alignment: .leading, spacing: 12 * scale) {
                header
                StatusStrip()   // 워치 · GPS · iCloud 상태
                HoleChipBar(holes: holes, currentIndex: round.currentHoleIndex) { index in
                    move(by: index - round.currentHoleIndex)
                }
                .padding(.horizontal, -20) // 화면 끝까지

                if let hole = round.currentHole {
                    HoleInfoCard(hole: hole, onEdit: { editingHole = hole }, onMap: { mapHole = hole })
                        .gesture(
                            DragGesture(minimumDistance: 30).onEnded { value in
                                if value.translation.width < -40 { move(by: 1) }
                                else if value.translation.width > 40 { move(by: -1) }
                            }
                        )
                    StrokeCounter(
                        hole: hole,
                        onChange: { delta in
                            withAnimation(.snappy) { round.adjustCurrentHole(by: delta) }
                            if delta > 0 { stampShot(on: hole, isPutt: false) }
                            commit()
                        },
                        onPutt: { delta in
                            withAnimation(.snappy) { round.recordPutt(delta) }
                            if delta > 0 { stampShot(on: hole, isPutt: true) }
                            commit()
                        },
                        onPenalty: { delta in
                            withAnimation(.snappy) { round.recordPenalty(delta) }
                            commit()
                        }
                    )

                    NextHoleButton(round: round) {
                        if round.currentHoleIndex >= holes.count - 1 {
                            confirmFinish = true
                        } else {
                            move(by: 1)
                        }
                    }
                    .spotlightAnchor(.nextHole)

                    if !round.sortedCompanions.isEmpty {
                        CompanionStrip(round: round)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        // 내용이 화면보다 작으면 스크롤되지 않음 (일행이 많을 때만 스크롤)
        .scrollBounceBehavior(.basedOnSize)
    }

    private var header: some View {
        HStack(alignment: .center) {
            HStack(spacing: 10) {
                VirdieWordmark(height: 22)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text(round.date.formatted(.dateTime.month().day()))
                        Text("·")
                        Image(systemName: "stopwatch")
                        // 라운드 시작부터 지난 시간 (자동으로 계속 갱신)
                        Text(round.date, style: .timer)
                            .monospacedDigit()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                    Text(round.courseName)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            Spacer()
            HStack(spacing: 14) {
                if round.inviteCode != nil {
                    Button { showInvite = true } label: {
                        Image(systemName: "person.badge.plus")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("초대코드 보기")
                }
                Button { showRoundInfo = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 16, weight: .semibold))
                }
                .accessibilityLabel("라운드 정보 수정")
                Button("종료") { confirmFinish = true }
                    .font(.subheadline.weight(.semibold))
            }
            .tint(Theme.green)
        }
    }

    private var finishMessage: String {
        let played = round.playedHoleCount
        let total = round.sortedHoles.count
        if played < total {
            return "\(total)홀 중 \(played)홀을 기록했어요. 중간 저장하면 홈에서 이어서 기록할 수 있어요."
        }
        return "완료한 라운드는 스코어카드와 분석에서 볼 수 있어요."
    }

    private func move(by delta: Int) {
        guard delta != 0 else { return }
        withAnimation(.snappy) { round.moveHole(by: delta) }
        commit()
    }

    private func commit() {
        RoundSync.commit(round, in: context)
    }

    /// + 를 누른 순간의 위치를 샷 위치로 기록 (위치가 늦게 들어오면 그때 기록하고 다시 동기화)
    private func stampShot(on hole: HoleScore, isPutt: Bool) {
        ShotLocator.shared.stamp { point in
            hole.addShot(point, isPutt: isPutt)
            RoundSync.commit(round, in: context)
        }
    }
}

// MARK: - 홀 칩 (1~18)

struct HoleChipBar: View {
    @Environment(\.playScale) private var scale
    let holes: [HoleScore]
    let currentIndex: Int
    let onSelect: (Int) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(holes.enumerated()), id: \.element.number) { index, hole in
                        let isCurrent = index == currentIndex
                        Button { onSelect(index) } label: {
                            VStack(spacing: 4) {
                                Text("\(hole.number)")
                                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                                    .foregroundStyle(isCurrent ? Color.white : Theme.ink)
                                    .frame(width: 38 * scale, height: 38 * scale)
                                    .background(isCurrent ? Theme.green : Theme.card, in: Circle())
                                Circle()
                                    .fill(Theme.resultDot(diff: hole.strokes - hole.par))
                                    .frame(width: 6, height: 6)
                                    .opacity(hole.strokes > 0 && !isCurrent ? 1 : 0)
                            }
                        }
                        .buttonStyle(PressScaleStyle())
                        .id(index)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .onAppear { proxy.scrollTo(currentIndex, anchor: .center) }
            .onChange(of: currentIndex) { _, newValue in
                withAnimation(.snappy) { proxy.scrollTo(newValue, anchor: .center) }
            }
        }
    }
}

// MARK: - 홀 정보 카드

struct HoleInfoCard: View {
    @Environment(\.playScale) private var scale
    let hole: HoleScore
    var onEdit: (() -> Void)? = nil
    /// 그린 거리를 누르면 홀 지도 열기
    var onMap: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(hole.number)번 홀")
                    .font(.system(size: 21 * scale, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text(info)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                if let last = hole.lastShotDistance {
                    HStack(spacing: 2) {
                        Label("직전 샷 \(last)m", systemImage: "figure.golf")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.green)
                        HelpButton("직전 샷 거리", "직전에 + 를 누른 곳에서 이번에 + 를 누른 곳까지의 거리예요. 공 옆에서 치기 직전에 + 를 눌러야 정확해요.", size: 18)
                    }
                }
            }
            Spacer()
            // 버튼으로 보이도록: 테두리 + '지도·핀' 캡슐 (거리 측정, 그린 핀 설정)
            Button { onMap?() } label: {
                GreenDistanceBadge(hole: hole)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityHint("홀 지도를 열어 거리를 재거나 그린 위치를 정해요")
            .spotlightAnchor(.greenButton)
            if let onEdit {
                Button(action: onEdit) {
                    Image(systemName: "pencil")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.green)
                        .frame(width: 34, height: 34)
                        .background(Theme.greenSoft, in: Circle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel("파·핸디캡·거리 수정")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .virdieCard(padding: 14 * scale)
        .contentShape(Rectangle())
    }

    private var info: String {
        var parts = ["파 \(hole.par)"]
        if let distance = hole.distance { parts.append("\(distance)m") }
        parts.append("핸디캡 \(hole.strokeIndex)")
        return parts.joined(separator: " · ")
    }
}

/// 그린까지 남은 거리 + 지도 버튼. 그린 위치가 없으면 "그린 찍기"(주황)로 눈에 띄게
/// (사용자 피드백: 거리 표시인 줄만 알고 누를 수 있는 버튼인 줄 몰랐음 → 버튼 모양으로)
struct GreenDistanceBadge: View {
    @Environment(\.playScale) private var scale
    let hole: HoleScore
    private var locator: ShotLocator { .shared }

    var body: some View {
        let meters = locator.distance(to: hole.greenPoint)
        let noGreen = hole.greenPoint == nil
        let tint = noGreen ? Theme.birdie : Theme.green
        VStack(spacing: 3 * scale) {
            HStack(spacing: 3) {
                Image(systemName: "flag.fill")
                    .font(.system(size: 10, weight: .bold))
                Text("그린까지")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(Theme.secondary)

            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(meters.map { "\($0)" } ?? "–")
                    .font(.system(size: 24 * scale, weight: .heavy, design: .rounded))
                    .foregroundStyle(meters == nil ? Theme.secondary : Theme.green)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(meters ?? 0)))
                if meters != nil {
                    Text("m")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.green)
                } else if !noGreen {
                    Text("GPS 대기")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .padding(.leading, 3)
                }
            }

            // 그린 앞·뒤 (가운데 ±12m 추정)
            if let fb = locator.frontBack(to: hole.greenPoint) {
                Text("앞 \(fb.front) · 뒤 \(fb.back)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondary)
            }

            HStack(spacing: 3) {
                Image(systemName: noGreen ? "mappin.and.ellipse" : "map.fill")
                Text(noGreen ? "그린 찍기" : "지도·거리")
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .heavy))
            }
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(tint, in: Capsule())
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8 * scale)
        .frame(minWidth: 92)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(tint.opacity(0.45), lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(meters.map { "그린까지 \($0)미터, 지도 열기" } ?? (noGreen ? "그린 위치 없음, 눌러서 그린 찍기" : "GPS 대기 중, 지도 열기"))
    }
}

// MARK: - 큰 타수 입력

struct StrokeCounter: View {
    @Environment(\.playScale) private var scale
    let hole: HoleScore
    let onChange: (Int) -> Void
    let onPutt: (Int) -> Void
    let onPenalty: (Int) -> Void

    var body: some View {
        let diff = hole.strokes - hole.par
        let isBirdieOrBetter = hole.strokes > 0 && diff < 0

        VStack(spacing: 2 * scale) {
            // 위: 퍼트 +1 (타수도 함께 +1)
            RecordPill(icon: "flag.fill", title: "퍼트", count: hole.putts,
                       tint: Theme.green, onAdd: { onPutt(1) }, onRemove: { onPutt(-1) })
                .spotlightAnchor(.puttPill)

            HStack {
                CircleIconButton(systemName: "minus", size: 68 * scale) { onChange(-1) }
                    .disabled(hole.strokes == 0)
                    .opacity(hole.strokes == 0 ? 0.5 : 1)
                Spacer(minLength: 0)
                ZStack {
                    if isBirdieOrBetter {
                        BirdieBurst()
                            .frame(width: 124 * scale, height: 124 * scale)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                    Text(hole.strokes > 0 ? "\(hole.strokes)" : "–")
                        .font(.system(size: 104 * scale, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(hole.strokes)))
                }
                .frame(height: 118 * scale)
                Spacer(minLength: 0)
                CircleIconButton(systemName: "plus", size: 76 * scale, fill: Theme.green, foreground: .white, glow: true) {
                    onChange(1)
                }
                .spotlightAnchor(.plusButton)
            }

            Text(hole.strokes > 0 ? hole.termLabel : "샷 하기 직전, 공 옆에서 + 를 눌러 주세요")
                .font(hole.strokes > 0 ? .system(size: 19 * scale, weight: .heavy) : .footnote)
                .foregroundStyle(hole.strokes > 0 ? Theme.resultText(diff: diff) : Theme.secondary)
                .contentTransition(.opacity)

            // 아래: 벌타 +1 (타수도 함께 +1)
            RecordPill(icon: "exclamationmark.triangle.fill", title: "벌타", count: hole.penalties,
                       tint: Theme.penalty, onAdd: { onPenalty(1) }, onRemove: { onPenalty(-1) })
                .padding(.top, 4 * scale)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: hole.strokes)
    }
}

/// 퍼트/벌타 기록용 캡슐 버튼. 탭 = +1, 길게 누르기 = -1
struct RecordPill: View {
    @Environment(\.playScale) private var scale
    let icon: String
    let title: String
    let count: Int
    let tint: Color
    let onAdd: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            stepButton("minus", filled: false, action: onRemove)
                .disabled(count == 0)
                .opacity(count == 0 ? 0.35 : 1)
                .accessibilityLabel("\(title) 1 줄이기")

            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .bold))
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                Text("\(count)")
                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))
            }
            .foregroundStyle(count > 0 ? tint : Theme.ink)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title) \(count)")

            stepButton("plus", filled: true, action: onAdd)
                .accessibilityLabel("\(title) 1 추가")
        }
        .padding(.horizontal, 6)
        .frame(height: 40 * scale)
        .background(count > 0 ? tint.opacity(0.12) : Theme.card, in: Capsule())
        .overlay(Capsule().strokeBorder(count > 0 ? tint.opacity(0.35) : Theme.cardStroke, lineWidth: 1))
        .sensoryFeedback(.selection, trigger: count)
    }

    /// − / + 동그라미 버튼 (보이는 크기보다 넓게 눌림)
    private func stepButton(_ name: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(filled ? .white : tint)
                .frame(width: 28 * scale, height: 28 * scale)
                .background(filled ? tint : tint.opacity(0.14), in: Circle())
                .frame(width: 40, height: 40 * scale)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 다음 홀로 넘어가기 (마지막 홀이면 라운드 마치기)
struct NextHoleButton: View {
    @Environment(\.playScale) private var scale
    let round: Round
    let action: () -> Void

    var body: some View {
        let holes = round.sortedHoles
        let isLast = round.currentHoleIndex >= holes.count - 1
        let next = isLast ? nil : holes[round.currentHoleIndex + 1]

        Button(action: action) {
            HStack(spacing: 10) {
                Text(isLast ? "라운드 마치기" : "다음 홀")
                    .font(.system(size: 18, weight: .bold))
                if let next {
                    Text("\(next.number)번 홀 · 파 \(next.par)")
                        .font(.system(size: 15, weight: .medium))
                        .opacity(0.85)
                }
                Spacer(minLength: 0)
                Image(systemName: isLast ? "flag.checkered" : "arrow.right")
                    .font(.system(size: 17, weight: .bold))
            }
            // 다크 모드에서는 배경(ink)이 밝아지므로 글자는 앱 배경색으로 (항상 반대 대비)
            .foregroundStyle(isLast ? Theme.background : .white)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity)
            .frame(height: 50 * scale)
            .background(isLast ? Theme.ink : Theme.green, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: round.currentHoleIndex)
    }
}

/// 버디 이상일 때 숫자 뒤에 나타나는 은은한 축하 효과
struct BirdieBurst: View {
    private let dots: [(angle: Double, distance: CGFloat, size: CGFloat)] = [
        (-125, 1.05, 5), (-75, 1.12, 4), (-25, 1.06, 6), (20, 1.14, 3), (160, 1.1, 4), (205, 1.02, 3)
    ]

    var body: some View {
        GeometryReader { geo in
            let radius = min(geo.size.width, geo.size.height) / 2
            ZStack {
                Circle().stroke(Theme.birdie.opacity(0.25), lineWidth: 1.5)
                ForEach(dots.indices, id: \.self) { i in
                    let dot = dots[i]
                    Circle()
                        .fill(Theme.birdie.opacity(0.85))
                        .frame(width: dot.size, height: dot.size)
                        .offset(x: cos(dot.angle * .pi / 180) * radius * dot.distance,
                                y: sin(dot.angle * .pi / 180) * radius * dot.distance)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 하단 합계 바

struct TotalBar: View {
    @Environment(\.playScale) private var scale
    let round: Round
    let onMove: (Int) -> Void

    var body: some View {
        let holes = round.sortedHoles
        let front = holes.prefix(9).reduce(0) { $0 + $1.strokes }
        let back = holes.dropFirst(9).reduce(0) { $0 + $1.strokes }
        let toPar = round.toPar
        let parColor = toPar < 0 ? Theme.birdieText : (toPar > 0 ? Theme.ink : Theme.green)

        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("합계")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(round.totalStrokes)")
                        .font(.system(size: 34 * scale, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(round.totalStrokes)))
                    Text(ScoringEngine.toParText(toPar))
                        .font(.system(size: 19 * scale, weight: .heavy, design: .rounded))
                        .foregroundStyle(parColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(parColor.opacity(0.1), in: Capsule())
                }
                Text(back > 0 ? "전반 \(front) · 후반 \(back)" : "전반 \(front)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            arrow("chevron.left", disabled: round.currentHoleIndex == 0) { onMove(-1) }
            arrow("chevron.right", disabled: round.currentHoleIndex >= holes.count - 1) { onMove(1) }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 10 * scale)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Theme.cardStroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 14, y: 4)
    }

    private func arrow(_ name: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Theme.green)
                .frame(width: 44 * scale, height: 44 * scale)
                .background(Theme.greenSoft, in: Circle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }
}

// MARK: - 라운드가 없을 때 (홈)

struct PlayEmptyView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Round> { $0.isFinished }, sort: \Round.date, order: .reverse)
    private var finishedRounds: [Round]
    @Query(filter: #Predicate<Round> { !$0.isFinished && $0.isPaused }, sort: \Round.updatedAt, order: .reverse)
    private var pausedRounds: [Round]
    @Binding var showNewRound: Bool
    @Binding var showJoin: Bool
    @State private var detailRound: Round?
    /// 지난 기록에서 고른 달
    @State private var selectedMonth: RoundMonth?
    /// 홈에 바로 보여 줄 최근 라운드 수 (나머지는 월별로 묶음)
    private let recentCount = 3
    @AppStorage("virdie.myName") private var savedName = ""
    @State private var showSettings = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(spacing: 14) {
                    VirdieWordmark(height: 54)
                    Text(savedName.isEmpty ? "오늘의 라운드를 시작해 볼까요?" : "\(savedName)님, 오늘의 라운드를 시작해 볼까요?")
                        .multilineTextAlignment(.center)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Text("탭 한 번에 1타. 스코어는 Virdie가 챙길게요.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                    Button { showNewRound = true } label: {
                        Label("새 라운드 시작", systemImage: "flag.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Theme.green, in: Capsule())
                            .shadow(color: Theme.green.opacity(0.3), radius: 12, y: 6)
                    }
                    .buttonStyle(PressScaleStyle())
                    .spotlightAnchor(.newRoundButton)
                    .padding(.top, 6)

                    Button { showJoin = true } label: {
                        Label("초대코드로 참가", systemImage: "person.2")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Theme.green)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.greenSoft, in: Capsule())
                    }
                    .buttonStyle(PressScaleStyle())
                    .spotlightAnchor(.joinButton)
                }
                .frame(maxWidth: .infinity)
                .virdieCard(padding: 24)
                .padding(.top, 24)

                if !pausedRounds.isEmpty {
                    Text("이어서 기록하기")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    ForEach(pausedRounds) { round in
                        PausedRoundRow(round: round) { resume(round) }
                            .contextMenu {
                                Button("라운드 완료로 저장", systemImage: "checkmark.circle") {
                                    round.finish()
                                    RoundSync.commit(round, in: context)
                                }
                                Button("삭제", systemImage: "trash", role: .destructive) {
                                    context.delete(round)
                                    try? context.save()
                                }
                            }
                    }
                }

                if !finishedRounds.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        Text("최근 라운드")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text("전체 \(finishedRounds.count)라운드")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondary)
                    }
                    ForEach(finishedRounds.prefix(recentCount)) { round in
                        Button { detailRound = round } label: { RecentRoundRow(round: round) }
                            .buttonStyle(PressScaleStyle())
                            .contextMenu {
                                Button("삭제", systemImage: "trash", role: .destructive) {
                                    context.delete(round)
                                    try? context.save()
                                }
                            }
                    }

                    // 개발용: 워치에서 받은 스윙 데이터 (있을 때만 보임)
                    SwingDataCard()

                    // 나머지는 월별로 한 줄씩
                    let months = RoundMonth.group(Array(finishedRounds.dropFirst(recentCount)))
                    if !months.isEmpty {
                        Text("지난 기록")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(Theme.ink)
                            .padding(.top, 6)
                        VStack(spacing: 0) {
                            ForEach(months) { month in
                                Button { selectedMonth = month } label: { RoundMonthRow(month: month) }
                                    .buttonStyle(.plain)
                                if month.id != months.last?.id {
                                    Divider().padding(.leading, 18)
                                }
                            }
                        }
                        .virdieCard(padding: 0)
                    }
                }
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
        // 첫 라운드를 마친 뒤 홈에서 한 번: 그린 위치 미리 찍기 안내
        .firstTimeTip(.afterFirstRound, isActive: !finishedRounds.isEmpty)

        .sheet(item: $detailRound) { round in
            RoundDetailSheet(round: round)
        }
        .sheet(item: $selectedMonth) { month in
            RoundMonthSheet(month: month)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 8) {
                // 설정: 닉네임·데이터 전송·백업·안내/튜토리얼·처리방침
                Button { showSettings = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "person.crop.circle")
                        Text(savedName.isEmpty ? "설정" : savedName)
                            .lineLimit(1)
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.green)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.greenSoft, in: Capsule())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel("설정")
                .spotlightAnchor(.helpButton)
            }
            .padding(.trailing, 20)
            .padding(.top, 4)
        }
        // 처음 홈: 시작 버튼들 위치 하이라이트
        .spotlightTour("home", steps: [
            SpotlightStep(id: .newRoundButton, title: "새 라운드",
                          message: "여기서 시작해요. 혼자 기록할지, 초대코드로 일행과 같이 기록할지 고를 수 있어요."),
            SpotlightStep(id: .joinButton, title: "초대코드로 참가",
                          message: "일행이 만든 라운드의 초대코드를 받았다면 여기에 입력하세요."),
            SpotlightStep(id: .helpButton, title: "설정",
                          message: "닉네임, 데이터 전송, 백업 상태, 사용법 다시 보기가 여기 모여 있어요. 안내가 귀찮으면 여기서 끌 수 있어요."),
        ], isActive: finishedRounds.isEmpty || FirstTip.afterFirstRound.isDone)
    }

    private func resume(_ round: Round) {
        try? RoundRepository.pauseActiveRounds(in: context, except: round)
        withAnimation(.snappy) { round.resume() }
        RoundSync.commit(round, in: context)
        WatchLauncher.startGolfWorkoutOnWatch()
    }
}

/// 중간 저장된 라운드 카드
struct PausedRoundRow: View {
    let round: Round
    let onResume: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(round.courseName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("\(round.sortedHoles.count)홀 중 \(round.playedHoleCount)홀 · \(round.totalStrokes)타 (\(ScoringEngine.toParText(round.toPar)))")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                Text(round.date.formatted(.dateTime.month().day().hour().minute()))
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
            }
            Spacer()
            Button(action: onResume) {
                Label("이어하기", systemImage: "play.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Theme.green, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
        }
        .virdieCard()
    }
}

struct RecentRoundRow: View {
    let round: Round

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(round.courseName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(round.date.formatted(.dateTime.year().month().day()))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(round.totalStrokes)")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text(ScoringEngine.toParText(round.toPar))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(round.toPar < 0 ? Theme.birdieText : Theme.secondary)
            }
        }
        .virdieCard()
    }
}

// MARK: - 스윙 데이터 (오토 샷 트래킹 개발용)

/// 워치의 "스윙 데이터 수집 모드"로 모인 파일을 묶어서 공유
struct SwingDataCard: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var sessionCount = 0
    @State private var zipURL: URL?
    @State private var confirmDelete = false
    @State private var askConsent = false
    @State private var uploadOn = SwingUploadConsent.isOn

    var body: some View {
        Group {
            if sessionCount > 0 {
              VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Theme.green)
                        .frame(width: 40, height: 40)
                        .background(Theme.greenSoft, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 2) {
                            Text("스윙 데이터 \(sessionCount)라운드")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            HelpButton("스윙 데이터", "워치 설정에서 '스윙 데이터 수집'을 켜면 라운드 중 손목 움직임이 기록돼요. 이 데이터로 스윙·퍼트를 감지해 타수 추가를 제안하는 기능을 개선해요.", size: 18)
                        }
                        Text("오토 샷 트래킹 개발용 · 워치에서 받음")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    if let zipURL {
                        ShareLink(item: zipURL) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(Theme.green)
                        }
                    }
                    Button { confirmDelete = true } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                    }
                    .buttonStyle(.plain)
                }
                if FirebaseSync.isAvailable {
                    Divider()
                    Toggle(isOn: $uploadOn) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("개발자에게 자동 전송")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            Text(uploadOn ? "새 데이터가 오면 자동으로 보내요" : "꺼져 있어요 · 자동 타수 제안 개선에 쓰여요")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    .tint(Theme.green)
                    .onChange(of: uploadOn) { _, on in SwingUploadConsent.isOn = on }
                }
              }
                .virdieCard(padding: 14)
                .confirmationDialog("받은 스윙 데이터를 모두 지울까요?", isPresented: $confirmDelete,
                                    titleVisibility: .visible) {
                    Button("모두 삭제", role: .destructive) {
                        SwingDataFiles.deleteAll()
                        refresh()
                    }
                }
            }
        }
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { _, phase in if phase == .active { refresh() } }
        // 앱을 보고 있는 중에 워치에서 파일이 도착해도 바로 나타나게
        .onReceive(NotificationCenter.default.publisher(for: .swingDataReceived)) { _ in refresh() }
        .sheet(isPresented: $askConsent, onDismiss: { uploadOn = SwingUploadConsent.isOn }) {
            SwingUploadConsentSheet()
        }
    }

    private func refresh() {
        sessionCount = SwingDataFiles.sessions().count
        zipURL = sessionCount > 0 ? SwingDataFiles.zipAll() : nil
        // 스윙 데이터가 처음 생겼을 때 한 번만 동의 묻기
        if sessionCount > 0, FirebaseSync.isAvailable, !SwingUploadConsent.hasAsked { askConsent = true }
    }
}

// MARK: - 지난 기록 (월별 묶음)

struct RoundMonth: Identifiable, Hashable {
    let id: String          // "2026-12"
    let title: String       // "2026년 12월"
    let rounds: [Round]

    var average: Double {
        Double(rounds.reduce(0) { $0 + $1.totalStrokes }) / Double(max(rounds.count, 1))
    }
    var best: Int? { rounds.map(\.totalStrokes).min() }

    static func == (lhs: RoundMonth, rhs: RoundMonth) -> Bool { lhs.id == rhs.id && lhs.rounds.count == rhs.rounds.count }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// 최신 달이 위로 오도록 월별로 묶음
    static func group(_ rounds: [Round]) -> [RoundMonth] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: rounds) { round -> String in
            let c = calendar.dateComponents([.year, .month], from: round.date)
            return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
        }
        return grouped.keys.sorted(by: >).map { key in
            let parts = key.split(separator: "-")
            let title = "\(parts[0])년 \(Int(parts[1]) ?? 0)월"
            let list = grouped[key]!.sorted { $0.date > $1.date }
            return RoundMonth(id: key, title: title, rounds: list)
        }
    }
}

struct RoundMonthRow: View {
    let month: RoundMonth

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(month.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text("\(month.rounds.count)라운드 · 평균 \(String(format: "%.1f", month.average))"
                     + (month.best.map { " · 베스트 \($0)" } ?? ""))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}

/// 한 달 동안의 라운드 목록
struct RoundMonthSheet: View {
    @Environment(\.dismiss) private var dismiss
    let month: RoundMonth
    @State private var detailRound: Round?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(month.rounds) { round in
                        Button { detailRound = round } label: { RecentRoundRow(round: round) }
                            .buttonStyle(PressScaleStyle())
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle(month.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { dismiss() }.tint(Theme.green)
                }
            }
            .sheet(item: $detailRound) { round in
                RoundDetailSheet(round: round)
            }
        }
    }
}

#Preview("플레이") {
    RootView()
        .modelContainer(SharedStore.preview)
}
