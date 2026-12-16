//
//  RoundInfoSheet.swift
//  Virdie iOS 앱 타깃 — 라운드 정보와 18홀 코스 정보(파·핸디캡)를 한 번에 수정
//

import SwiftData
import SwiftUI

struct RoundInfoSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var round: Round

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    roundCard
                    playersCard
                    courseCard
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
            .background(Theme.background)
            .navigationTitle("라운드 정보")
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
        .onDisappear {
            round.updatedAt = .now
            RoundSync.commit(round, in: context)
        }
    }

    // MARK: 라운드 정보

    private var roundCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                label("골프장")
                TextField("골프장 이름", text: $round.courseName)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .padding(12)
                    .background(Theme.control.opacity(0.6),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            HStack {
                label("날짜")
                Spacer()
                DatePicker("날짜", selection: $round.date, displayedComponents: [.date, .hourAndMinute])
                    .labelsHidden()
                    .tint(Theme.green)
            }
            HStack {
                label("코스 핸디캡")
                Spacer()
                CapsuleStepper(value: round.courseHandicap, range: -10...54) {
                    round.courseHandicap = $0
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                label("계산 방식")
                PillSegment(
                    options: [
                        PillOption(value: ScoringFormat.stroke, label: "스트로크"),
                        PillOption(value: ScoringFormat.stableford, label: "스테이블포드"),
                        PillOption(value: ScoringFormat.modifiedStableford, label: "변형"),
                    ],
                    selection: round.format,
                    allowsDeselect: false
                ) { newValue in
                    if let newValue { round.format = newValue }
                }
            }
        }
        .virdieCard(padding: 18)
    }

    // MARK: 이름 (같이 치기면 동반자 화면에도 바로 반영)

    private var playersCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            label(round.isSharedGame ? "닉네임" : "이름")
            nameRow(icon: "person.fill", text: $round.myName, placeholder: "내 이름", editable: true)
            ForEach(round.sortedCompanions) { companion in
                nameRow(icon: companion.isRemoteUser ? "iphone" : "person",
                        text: Bindable(companion).name,
                        placeholder: "동반자",
                        editable: round.canEdit(companion) && !companion.isRemoteUser)
            }
            if round.sortedCompanions.contains(where: \.isRemoteUser) {
                Text("자기 Virdie 앱으로 참가한 사람의 닉네임과 타수는 본인만 바꿀 수 있어요.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .virdieCard(padding: 18)
    }

    private func nameRow(icon: String, text: Binding<String>, placeholder: String, editable: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(Theme.green)
                .frame(width: 20)
            TextField(placeholder, text: text)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(editable ? Theme.ink : Theme.secondary)
                .disabled(!editable)
        }
        .padding(12)
        .background(Theme.control.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: 홀별 파·핸디캡

    private var courseCard: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                label("홀별 파 · 핸디캡")
                Spacer()
                Text("파 \(round.totalPar)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 6)

            if !round.hasValidStrokeIndexes {
                Label("핸디캡 번호가 겹치거나 빠진 홀이 있어요", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.birdieText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 6)
            }

            HStack {
                Text("홀").frame(width: 34, alignment: .leading)
                Text("파")
                Spacer()
                Text("핸디캡")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 6)

            ForEach(round.sortedHoles, id: \.number) { hole in
                Divider().padding(.leading, 18)
                HStack(spacing: 12) {
                    Text("\(hole.number)")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 34, alignment: .leading)
                    CapsuleStepper(value: hole.par, range: 3...6) {
                        round.setPar($0, for: hole)
                    }
                    Spacer()
                    StrokeIndexMenu(round: round, hole: hole) {}
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
            }
        }
        .padding(.bottom, 8)
        .virdieCard(padding: 0)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.ink)
    }
}
