//
//  ScorecardView.swift
//  Virdie iOS 앱 타깃 — "스코어카드" 탭
//  종이 스코어카드 관례: 버디는 동그라미, 이글은 이중 동그라미, 보기는 네모, 더블 이상은 이중 네모
//

import SwiftData
import SwiftUI
import WidgetKit

struct ScorecardTab: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Round.date, order: .reverse) private var rounds: [Round]
    @State private var selectedID: UUID?
    @State private var confirmDelete = false
    @State private var isEditing = false
    @State private var editingHole: HoleScore?
    @State private var showRoundInfo = false
    @State private var resumedMessage = false

    private var round: Round? {
        rounds.first { $0.id == selectedID } ?? rounds.first(where: { $0.isActive }) ?? rounds.first
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if let round {
                        if isEditing { editBanner }
                        ScorecardContent(round: round, onEditHole: isEditing ? { editingHole = $0 } : nil)
                    } else {
                        Text("아직 기록한 라운드가 없어요.\n플레이 탭에서 새 라운드를 시작해 보세요.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity)
                            .virdieCard(padding: 24)
                    }
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(item: $editingHole) { hole in
            if let round { HoleEditorSheet(round: round, hole: hole, showsScore: true) }
        }
        .sheet(isPresented: $showRoundInfo) {
            if let round { RoundInfoSheet(round: round) }
        }
        .alert("이어서 기록할 수 있어요", isPresented: $resumedMessage) {
            Button("확인", role: .cancel) {}
        } message: {
            Text("플레이 탭에서 이 라운드를 계속 기록하세요. 진행 중이던 다른 라운드는 중간 저장했어요.")
        }
        .onChange(of: selectedID) { isEditing = false }
        .confirmationDialog("이 라운드를 삭제할까요?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("삭제", role: .destructive) {
                if let round {
                    context.delete(round)
                    try? context.save()
                    WidgetCenter.shared.reloadAllTimelines()
                    LiveActivityManager.sync(try? RoundRepository.activeRound(in: context))
                    selectedID = nil
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text("스코어카드")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Theme.ink)
                if let round {
                    Menu {
                        ForEach(rounds) { item in
                            Button {
                                selectedID = item.id
                            } label: {
                                Text("\(item.courseName) · \(item.date.formatted(.dateTime.month().day()))\(statusText(item))")
                            }
                        }
                        Divider()
                        Button(isEditing ? "수정 끝내기" : "기록 수정", systemImage: "pencil") {
                            withAnimation(.snappy) { isEditing.toggle() }
                        }
                        Button("라운드 정보 · 코스 수정", systemImage: "slider.horizontal.3") { showRoundInfo = true }
                        if !round.isActive {
                            Button("이어서 기록하기", systemImage: "play.fill") { reopen(round) }
                        }
                        Divider()
                        Button("이 라운드 삭제", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    } label: {
                        HStack(spacing: 4) {
                            Text("\(round.courseName) · \(round.date.formatted(.dateTime.month().day()))")
                            Image(systemName: "chevron.down").font(.footnote.weight(.bold))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.green)
                    }
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 10) {
                VirdieWordmark(height: 24)
                // 숨은 기능 입구: 메뉴 안에 있던 '기록 수정'을 눈에 보이게 + 이미지 공유
                if let round, !isEditing {
                  HStack(spacing: 8) {
                    ScorecardShareButton(round: round)
                    Button {
                        withAnimation(.snappy) { isEditing = true }
                    } label: {
                        Label("수정", systemImage: "pencil")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.green)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.greenSoft, in: Capsule())
                    }
                    .buttonStyle(PressScaleStyle())
                    .accessibilityLabel("기록 수정")
                  }
                }
            }
        }
    }

    private var editBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.tap.fill")
                .foregroundStyle(Theme.green)
            Text("수정할 홀의 번호나 타수를 눌러 주세요")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Spacer()
            Button("완료") { withAnimation(.snappy) { isEditing = false } }
                .font(.subheadline.weight(.bold))
                .tint(Theme.green)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.greenSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func statusText(_ item: Round) -> String {
        if item.isActive { return " (진행 중)" }
        if item.isPaused { return " (중간 저장)" }
        return ""
    }

    private func reopen(_ round: Round) {
        try? RoundRepository.pauseActiveRounds(in: context, except: round)
        round.resume()
        RoundSync.commit(round, in: context)
        resumedMessage = true
    }
}

/// 요약 + 전반/후반 표 (라운드 상세 시트에서도 재사용)
struct ScorecardContent: View {
    let round: Round
    /// 값이 있으면 수정 모드: 홀 번호·타수를 누르면 호출
    var onEditHole: ((HoleScore) -> Void)? = nil

    var body: some View {
        let holes = round.sortedHoles
        let stats = round.stats

        VStack(spacing: 16) {
            HStack(spacing: 0) {
                summary("총타수", "\(stats.totalStrokes)")
                summary("파 대비", ScoringEngine.toParText(stats.toPar),
                        color: stats.toPar < 0 ? Theme.birdieText : Theme.ink)
                summary("퍼트", "\(stats.totalPutts)")
                if round.format != .stroke {
                    summary("포인트", "\(round.formatTotal)", color: Theme.green)
                }
            }
            .virdieCard(padding: 18)

            if !round.sortedCompanions.isEmpty {
                LeaderboardCard(round: round)
            }

            ScorecardGrid(title: "전반 OUT", holes: Array(holes.prefix(9)), onEditHole: onEditHole,
                          myName: round.sortedCompanions.isEmpty ? nil : round.myName,
                          companions: round.sortedCompanions)
            if holes.count > 9 {
                ScorecardGrid(title: "후반 IN", holes: Array(holes.dropFirst(9)), onEditHole: onEditHole,
                              myName: round.sortedCompanions.isEmpty ? nil : round.myName,
                              companions: round.sortedCompanions)
            }

            // 범례 (종이 스코어카드 관례)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10, alignment: .leading)],
                      alignment: .leading, spacing: 8) {
                legend(mark: Circle().fill(Theme.birdie), text: "알바트로스↑·홀인원")
                legend(mark: ZStack {
                    Circle().stroke(Theme.birdie, lineWidth: 1.5)
                    Circle().stroke(Theme.birdie, lineWidth: 1.5).padding(2.5)
                }, text: "이글")
                legend(mark: Circle().stroke(Theme.birdie, lineWidth: 1.5), text: "버디")
                legend(mark: RoundedRectangle(cornerRadius: 3).stroke(Theme.bogey, lineWidth: 1.5), text: "보기")
                legend(mark: ZStack {
                    RoundedRectangle(cornerRadius: 3).stroke(Theme.double, lineWidth: 1.5)
                    RoundedRectangle(cornerRadius: 2).stroke(Theme.double, lineWidth: 1.5).padding(2.5)
                }, text: "더블 이상")
            }
            .font(.footnote)
            .foregroundStyle(Theme.secondary)
        }
    }

    private func summary(_ title: String, _ value: String, color: Color = Theme.ink) -> some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(size: 26, weight: .heavy, design: .rounded))
                .foregroundStyle(color)
            Text(title)
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func legend(mark: some View, text: String) -> some View {
        HStack(spacing: 6) {
            mark.frame(width: 14, height: 14)
            Text(text)
        }
    }
}

struct ScorecardGrid: View {
    let title: String
    let holes: [HoleScore]
    var onEditHole: ((HoleScore) -> Void)? = nil
    /// 동반자가 있으면 "타수" 대신 내 이름을 표시
    var myName: String? = nil
    var companions: [Companion] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.ink)

            Grid(horizontalSpacing: 0, verticalSpacing: 10) {
                GridRow {
                    label("홀")
                    ForEach(holes, id: \.number) { hole in
                        editable(hole) {
                            cell("\(hole.number)", color: onEditHole == nil ? Theme.secondary : Theme.green, weight: .semibold)
                        }
                    }
                    total("합")
                }
                Divider()
                GridRow {
                    label("파")
                    ForEach(holes, id: \.number) { cell("\($0.par)") }
                    total("\(holes.reduce(0) { $0 + $1.par })")
                }
                GridRow {
                    label("핸디캡")
                    ForEach(holes, id: \.number) { cell("\($0.strokeIndex)", color: Theme.secondary, size: 12) }
                    total("")
                }
                GridRow {
                    label(myName ?? "타수")
                    ForEach(holes, id: \.number) { hole in
                        editable(hole) { ScoreMark(strokes: hole.strokes, par: hole.par) }
                    }
                    total("\(holes.reduce(0) { $0 + $1.strokes })", strong: true)
                }
                ForEach(companions) { companion in
                    GridRow {
                        label(companion.name)
                        ForEach(holes, id: \.number) { hole in
                            ScoreMark(strokes: companion.strokes(at: hole.number - 1), par: hole.par)
                        }
                        total("\(holes.reduce(0) { $0 + companion.strokes(at: $1.number - 1) })", strong: true)
                    }
                }
                GridRow {
                    label(myName == nil ? "퍼트" : "내 퍼트")
                    ForEach(holes, id: \.number) { cell($0.putts > 0 ? "\($0.putts)" : "–", color: Theme.secondary) }
                    total("\(holes.reduce(0) { $0 + $1.putts })")
                }
            }
        }
        .virdieCard(padding: 16)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: 42, alignment: .leading)
    }

    /// 수정 모드일 때만 눌리는 칸으로 감쌈
    @ViewBuilder
    private func editable<Content: View>(_ hole: HoleScore, @ViewBuilder content: () -> Content) -> some View {
        if let onEditHole {
            Button { onEditHole(hole) } label: {
                content()
                    .padding(.vertical, 2)
                    .background(Theme.greenSoft.opacity(0.6), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .padding(.horizontal, 1)
            }
            .buttonStyle(.plain)
        } else {
            content()
        }
    }

    private func cell(_ text: String, color: Color = Theme.ink,
                      size: CGFloat = 15, weight: Font.Weight = .medium) -> some View {
        Text(text)
            .font(.system(size: size, weight: weight, design: .rounded))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
    }

    private func total(_ text: String, strong: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 15, weight: strong ? .heavy : .bold, design: .rounded))
            .foregroundStyle(Theme.ink)
            .frame(width: 34)
    }
}

/// 동반자 순위 (입력한 홀 기준 파 대비)
struct LeaderboardCard: View {
    let round: Round

    private struct Entry: Identifiable {
        let id: String
        let name: String
        let total: Int
        let toPar: Int
        let played: Int
        let isMe: Bool
    }

    var body: some View {
        let pars = round.pars
        let entries = ([Entry(id: "me", name: round.myName, total: round.totalStrokes, toPar: round.toPar,
                              played: round.playedHoleCount, isMe: true)]
                       + round.sortedCompanions.map {
                           Entry(id: $0.id.uuidString, name: $0.name, total: $0.totalStrokes,
                                 toPar: $0.toPar(pars: pars), played: $0.playedHoleCount, isMe: false)
                       })
            .sorted { ($0.played == 0 ? Int.max : $0.toPar) < ($1.played == 0 ? Int.max : $1.toPar) }

        VStack(alignment: .leading, spacing: 10) {
            Text("순위")
                .font(.headline)
                .foregroundStyle(Theme.ink)
            ForEach(Array(entries.enumerated()), id: \.element.id) { rank, entry in
                HStack(spacing: 12) {
                    Text("\(rank + 1)")
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(rank == 0 ? Color.white : Theme.secondary)
                        .frame(width: 28, height: 28)
                        .background(rank == 0 ? Theme.green : Theme.control, in: Circle())
                    Text(entry.name + (entry.isMe ? " (나)" : ""))
                        .font(.system(size: 16, weight: entry.isMe ? .bold : .semibold))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer()
                    Text("\(entry.played)홀")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                    Text("\(entry.total)")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .frame(minWidth: 34, alignment: .trailing)
                    Text(ScoringEngine.toParText(entry.toPar))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(entry.toPar < 0 ? Theme.birdieText : Theme.secondary)
                        .frame(minWidth: 34, alignment: .trailing)
                }
            }
        }
        .virdieCard(padding: 18)
    }
}

/// 타수 + 종이 스코어카드식 표시
struct ScoreMark: View {
    let strokes: Int
    let par: Int

    /// 알바트로스 이하·홀인원은 칠한 동그라미 위에 흰 숫자
    private var isFilled: Bool { strokes > 0 && (strokes == 1 || strokes - par <= -3) }

    var body: some View {
        Text(strokes > 0 ? "\(strokes)" : "–")
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(isFilled ? .white : (strokes > 0 ? Theme.ink : Theme.secondary))
            .frame(width: 22, height: 22)
            .background {
                if isFilled { Circle().fill(Theme.birdie).padding(-3) }
            }
            .overlay {
                if strokes > 0, !isFilled { mark(strokes - par) }
            }
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func mark(_ diff: Int) -> some View {
        switch diff {
        case ...(-2):
            ZStack {
                Circle().stroke(Theme.birdie, lineWidth: 1.5)
                Circle().stroke(Theme.birdie, lineWidth: 1.5).padding(-3)
            }
        case -1:
            Circle().stroke(Theme.birdie, lineWidth: 1.5)
        case 0:
            EmptyView()
        case 1:
            RoundedRectangle(cornerRadius: 3).stroke(Theme.bogey, lineWidth: 1.5)
        default:
            ZStack {
                RoundedRectangle(cornerRadius: 3).stroke(Theme.double, lineWidth: 1.5)
                RoundedRectangle(cornerRadius: 4).stroke(Theme.double, lineWidth: 1.5).padding(-3)
            }
        }
    }
}

/// 최근 라운드를 눌렀을 때 보여 주는 시트
struct RoundDetailSheet: View {
    let round: Round
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                ScorecardContent(round: round).padding(20)
            }
            .background(Theme.background)
            .navigationTitle(round.courseName)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    ScorecardShareButton(round: round, compact: true).tint(Theme.green)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { dismiss() }.tint(Theme.green)
                }
            }
        }
    }
}

#Preview("스코어카드") {
    ScorecardTab()
        .modelContainer(SharedStore.preview)
}
