//
//  ScorecardShare.swift
//  Virdie iOS 앱 타깃 — 스코어카드를 이미지로 만들어 카카오톡 등으로 공유
//
//  스코어카드 탭 오른쪽 위 "공유", 지난 라운드 시트의 공유 버튼에서 열림
//  미리보기를 보고 → (동반자 점수 포함 여부 선택) → 공유 시트(카카오톡·메시지·사진 저장 등)
//  이미지는 항상 밝은 배경으로 만듦 (받는 사람 화면 설정과 상관없이 잘 보이도록)
//

import SwiftData
import SwiftUI

// MARK: - 공유 버튼 (스코어카드 탭·지난 라운드 시트 공통)

struct ScorecardShareButton: View {
    let round: Round
    var compact = false
    @State private var showShare = false

    var body: some View {
        Button { showShare = true } label: {
            if compact {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .semibold))
            } else {
                Label("공유", systemImage: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.green)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.greenSoft, in: Capsule())
            }
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel("스코어카드 이미지 공유")
        .sheet(isPresented: $showShare) {
            ScorecardShareSheet(round: round)
        }
    }
}

// MARK: - 미리보기 + 공유

struct ScorecardShareSheet: View {
    let round: Round
    @Environment(\.dismiss) private var dismiss
    @State private var includeCompanions = true
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Group {
                        if let image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                        } else {
                            ProgressView().frame(height: 300)
                        }
                    }
                    .padding(.horizontal, 8)

                    if !round.sortedCompanions.isEmpty {
                        Toggle(isOn: $includeCompanions) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("동반자 점수 포함")
                                    .font(.system(size: 16, weight: .semibold))
                                Text("끄면 내 점수만 보여요")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.secondary)
                            }
                        }
                        .tint(Theme.green)
                        .virdieCard(padding: 16)
                    }

                    if WebShare.isAvailable {
                        WebShareCard(round: round)
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) {
                if let image {
                    let picture = Image(uiImage: image)
                    ShareLink(item: picture,
                              preview: SharePreview("\(round.courseName) 스코어카드", image: picture)) {
                        Label("카카오톡 등으로 보내기", systemImage: "square.and.arrow.up")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(Theme.green, in: Capsule())
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }
            }
            .navigationTitle("스코어카드 공유")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }.tint(Theme.green)
                }
            }
            .task(id: includeCompanions) { render() }
        }
    }

    @MainActor
    private func render() {
        let card = ScorecardShareCard(round: round, includeCompanions: includeCompanions)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3                          // 390pt × 3 = 가로 1170px
        renderer.proposedSize = ProposedViewSize(width: ScorecardShareCard.width, height: nil)
        image = renderer.uiImage
    }
}

// MARK: - 웹 링크 공유 (앱 없이 브라우저로 실시간 스코어)

struct WebShareCard: View {
    let round: Round
    @Environment(\.modelContext) private var context
    @State private var working = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("웹 링크로 공유")
                .font(.system(size: 16, weight: .semibold))
            Text("링크를 받은 사람은 앱 없이 브라우저로 순위와 홀별 스코어를 볼 수 있고, 라운드 중에는 실시간으로 바뀌어요. 링크를 아는 누구나 이름과 점수(동반자 포함)를 볼 수 있어요.")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)

            if let url = WebShare.shared.link(for: round) {
                ShareLink(item: url, subject: Text("\(round.courseName) 스코어카드"),
                          message: Text("\(round.courseName) 스코어카드")) {
                    Label("링크 보내기", systemImage: "link")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Theme.greenSoft, in: Capsule())
                        .foregroundStyle(Theme.green)
                }
                Button(role: .destructive) {
                    run { try await WebShare.shared.stop(round, context: context) }
                } label: {
                    Text("공유 끊기 (링크로 더 이상 못 봄)")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .disabled(working)
            } else {
                Button {
                    run { _ = try await WebShare.shared.start(round, context: context) }
                } label: {
                    HStack {
                        if working { ProgressView().tint(Theme.green) }
                        Text(working ? "링크 만드는 중…" : "공유 링크 만들기")
                    }
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.greenSoft, in: Capsule())
                    .foregroundStyle(Theme.green)
                }
                .disabled(working)
            }

            if let errorText {
                Text(errorText).font(.footnote).foregroundStyle(.red)
            }
        }
        .virdieCard(padding: 16)
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        working = true
        errorText = nil
        Task { @MainActor in
            defer { working = false }
            do { try await action() } catch { errorText = error.localizedDescription }
        }
    }
}

// MARK: - 이미지로 그려지는 카드

struct ScorecardShareCard: View {
    static let width: CGFloat = 390

    let round: Round
    var includeCompanions = true

    private var companions: [Companion] { includeCompanions ? round.sortedCompanions : [] }

    var body: some View {
        let holes = round.sortedHoles
        let stats = round.stats

        VStack(alignment: .leading, spacing: 14) {
            // 머리: 로고 · 골프장 · 날짜
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(round.courseName)
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(2)
                    Text(round.date.formatted(.dateTime.year().month().day().weekday(.abbreviated)))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 8)
                VirdieWordmark(height: 22, style: .green)
            }

            // 큰 숫자: 총타수 · 파 대비 · 퍼트
            HStack(spacing: 0) {
                bigNumber("\(stats.totalStrokes)", "총타수", color: Theme.green, size: 40)
                bigNumber(ScoringEngine.toParText(stats.toPar), "파 대비",
                          color: stats.toPar < 0 ? Theme.birdieText : Theme.ink, size: 30)
                bigNumber("\(stats.totalPutts)", "퍼트", color: Theme.ink, size: 30)
                if round.format != .stroke {
                    bigNumber("\(round.formatTotal)", "포인트", color: Theme.green, size: 30)
                }
            }
            .padding(.vertical, 14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

            // 결과 요약: 버디 2 · 파 8 · 보기 6 …
            resultsLine(holes)

            if !companions.isEmpty {
                LeaderboardCard(round: round)
            }

            ScorecardGrid(title: "전반 OUT", holes: Array(holes.prefix(9)),
                          myName: companions.isEmpty ? nil : round.myName, companions: companions)
            if holes.count > 9 {
                ScorecardGrid(title: "후반 IN", holes: Array(holes.dropFirst(9)),
                              myName: companions.isEmpty ? nil : round.myName, companions: companions)
            }

            HStack {
                Spacer()
                Text("Virdie로 기록한 라운드")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                Spacer()
            }
        }
        .padding(18)
        .frame(width: Self.width)
        .background(Theme.background)
    }

    private func bigNumber(_ value: String, _ title: String, color: Color, size: CGFloat) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: size, weight: .heavy, design: .rounded))
                .foregroundStyle(color)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// 입력한 홀만 세어서 "이글 1 · 버디 2 · 파 8 · 보기 5 · 더블+ 2"
    @ViewBuilder
    private func resultsLine(_ holes: [HoleScore]) -> some View {
        let played = holes.filter { $0.strokes > 0 }
        let diffs = played.map { $0.strokes - $0.par }
        let items: [(String, Int, Color)] = [
            ("이글↑", diffs.filter { $0 <= -2 }.count, Theme.birdieText),
            ("버디", diffs.filter { $0 == -1 }.count, Theme.birdieText),
            ("파", diffs.filter { $0 == 0 }.count, Theme.green),
            ("보기", diffs.filter { $0 == 1 }.count, Theme.ink),
            ("더블+", diffs.filter { $0 >= 2 }.count, Theme.ink),
        ].filter { $0.1 > 0 }

        if !items.isEmpty {
            HStack(spacing: 6) {
                ForEach(items.indices, id: \.self) { index in
                    let item = items[index]
                    HStack(spacing: 3) {
                        Text(item.0)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                        Text("\(item.1)")
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .foregroundStyle(item.2)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Theme.card, in: Capsule())
                }
                Spacer(minLength: 0)
            }
        }
    }
}
