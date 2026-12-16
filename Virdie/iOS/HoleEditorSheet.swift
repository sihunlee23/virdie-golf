//
//  HoleEditorSheet.swift
//  Virdie iOS 앱 타깃 — 한 홀의 코스 정보(파·핸디캡·거리)와 기록 수정
//
//  - 플레이 화면: 홀 정보 카드의 ✏️ 버튼 → 코스 정보만 수정
//  - 스코어카드 수정 모드: 홀을 누르면 → 코스 정보 + 기록(타수·퍼트·벌타·페어웨이) 수정
//

import SwiftData
import SwiftUI

struct HoleEditorSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    let round: Round
    @Bindable var hole: HoleScore
    /// false면 코스 정보만 (플레이 중에는 타수를 메인 화면에서 입력하므로)
    var showsScore: Bool = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    courseCard
                    if showsScore { scoreCard }
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
            .background(Theme.background)
            .navigationTitle("\(hole.number)번 홀 수정")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                        .fontWeight(.bold)
                        .tint(Theme.green)
                }
            }
        }
        .presentationDetents(showsScore ? [.large] : [.medium, .large])
        .onDisappear { commit() }
    }

    // MARK: 코스 정보

    private var courseCard: some View {
        VStack(spacing: 0) {
            sectionHeader("코스 정보")
            row("파") {
                CapsuleStepper(value: hole.par, range: 3...6) {
                    round.setPar($0, for: hole)
                    commit()
                }
            }
            Divider().padding(.leading, 18)
            row("핸디캡", caption: "같은 번호를 쓰던 홀과 자동으로 맞바꿔요") {
                StrokeIndexMenu(round: round, hole: hole) { commit() }
            }
            Divider().padding(.leading, 18)
            row("거리") {
                HStack(spacing: 4) {
                    TextField("-", value: $hole.distance, format: .number)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 70)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                        .onChange(of: hole.distance) { hole.updatedAt = .now }
                    Text("m")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Theme.control.opacity(0.7), in: Capsule())
            }
        }
        .virdieCard(padding: 0)
    }

    // MARK: 기록

    private var scoreCard: some View {
        VStack(spacing: 0) {
            sectionHeader("기록")
            row("타수", caption: hole.strokes > 0 ? hole.termLabel : "미입력") {
                CapsuleStepper(value: hole.strokes, range: 0...Round.maxStrokesPerHole) {
                    hole.strokes = $0
                    hole.putts = min(hole.putts, hole.strokes)
                    touch()
                }
            }
            Divider().padding(.leading, 18)
            row("퍼트") {
                CapsuleStepper(value: hole.putts, range: 0...max(hole.strokes, 0)) {
                    hole.putts = $0
                    touch()
                }
            }
            if hole.par > 3 {
                Divider().padding(.leading, 18)
                row("페어웨이") {
                    PillSegment(
                        options: [
                            PillOption(value: FairwayResult.left, label: "좌측"),
                            PillOption(value: FairwayResult.hit, label: "안착"),
                            PillOption(value: FairwayResult.right, label: "우측"),
                        ],
                        selection: hole.fairway
                    ) { newValue in
                        hole.fairway = newValue
                        commit()
                    }
                    .frame(width: 196)
                }
            }
            Divider().padding(.leading, 18)
            row("벌타") {
                CapsuleStepper(value: hole.penalties, range: 0...5) {
                    hole.penalties = $0
                    touch()
                }
            }
        }
        .virdieCard(padding: 0)
    }

    // MARK: 공통

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }

    private func row<Trailing: View>(_ title: String, caption: String? = nil,
                                     @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                if let caption {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(Theme.secondary)
                }
            }
            Spacer()
            trailing()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private func touch() {
        hole.updatedAt = .now
        commit()
    }

    private func commit() {
        RoundSync.commit(round, in: context)
    }
}

/// 핸디캡(1~18) 선택 메뉴 — 라운드 정보 시트에서도 사용
struct StrokeIndexMenu: View {
    let round: Round
    let hole: HoleScore
    let onChange: () -> Void

    var body: some View {
        Menu {
            ForEach(1...max(round.sortedHoles.count, 1), id: \.self) { number in
                Button {
                    withAnimation(.snappy) { round.setStrokeIndex(number, for: hole) }
                    onChange()
                } label: {
                    if number == hole.strokeIndex {
                        Label("\(number)", systemImage: "checkmark")
                    } else {
                        Text("\(number)")
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                Text("\(hole.strokeIndex)")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 12, weight: .bold))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Theme.control.opacity(0.7), in: Capsule())
        }
    }
}
