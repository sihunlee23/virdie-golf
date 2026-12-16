//
//  StatsView.swift
//  Virdie iOS 앱 타깃 — "분석" 탭
//

import Charts
import SwiftData
import SwiftUI

enum StatsMode: Hashable {
    case overall, perRound
}

struct StatsView: View {
    @Query(filter: #Predicate<Round> { $0.isFinished }, sort: \Round.date)
    private var finishedRounds: [Round]

    @State private var mode: StatsMode = .overall
    @State private var selectedRoundID: UUID?

    var body: some View {
        let rounds = finishedRounds.filter { $0.totalStrokes > 0 }
        let combined = ScoringEngine.stats(for: rounds.flatMap(\.holeData))

        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text("분석")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        VirdieWordmark(height: 26)
                    }

                    if rounds.isEmpty {
                        Text("라운드를 종료하면 여기에서 기록을 분석해 드려요.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity)
                            .virdieCard(padding: 24)
                    } else {
                        PillSegment(
                            options: [
                                PillOption(value: StatsMode.overall, label: "전체 통계"),
                                PillOption(value: StatsMode.perRound, label: "라운드별"),
                            ],
                            selection: mode,
                            allowsDeselect: false
                        ) { newValue in
                            if let newValue { mode = newValue }
                        }

                        switch mode {
                        case .overall:
                            metricGrid(rounds: rounds, stats: combined)
                            trendCard(rounds: Array(rounds.suffix(10)))
                            distributionCard(stats: combined)
                            parAverageCard(stats: combined)
                            handicapCard(rounds: rounds)
                        case .perRound:
                            roundSection(rounds: rounds)
                        }
                    }
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
        }
    }

    // MARK: 지표 타일

    private func metricGrid(rounds: [Round], stats: RoundStats) -> some View {
        let average = Double(rounds.reduce(0) { $0 + $1.totalStrokes }) / Double(rounds.count)
        // 18홀을 모두 친 라운드 중 최저타 (없으면 전체 중 최저타)
        let full = rounds.filter { $0.playedHoleCount == $0.sortedHoles.count }
        let best = (full.isEmpty ? rounds : full).min { $0.totalStrokes < $1.totalStrokes }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
            MetricTile(title: "평균 타수", value: String(format: "%.1f", average),
                       caption: "\(rounds.count)라운드")
            MetricTile(title: "홀당 퍼트", value: stats.puttsPerHole.map { String(format: "%.2f", $0) } ?? "–",
                       caption: "총 \(stats.totalPutts)개")
            MetricTile(title: "베스트 스코어", value: best.map { "\($0.totalStrokes)" } ?? "–",
                       caption: best.map { Self.dateText($0.date) } ?? "")
            MetricTile(title: "그린 적중(GIR)", value: percent(stats.girPercent),
                       caption: "\(stats.greensInRegulation)/\(stats.girAttempts)")
                .overlay(alignment: .topTrailing) {
                    HelpButton("그린 적중(GIR)", "파보다 2타 적게 그린에 올린 홀의 비율이에요. 예) 파4에서 2타 만에 온 그린. 타수에서 퍼트 수를 빼서 계산하니 퍼트를 같이 기록해야 정확해요.", size: 18)
                        .padding(4)
                }
        }
    }

    private func percent(_ value: Double?) -> String {
        value.map { String(format: "%.0f%%", $0 * 100) } ?? "–"
    }

    // MARK: - 라운드별

    @ViewBuilder
    private func roundSection(rounds: [Round]) -> some View {
        let newestFirst = Array(rounds.reversed())
        let selected = newestFirst.first { $0.id == selectedRoundID } ?? newestFirst.first

        roundPicker(rounds: newestFirst, selectedID: selected?.id)

        if let round = selected {
            let stats = round.stats
            let overallAverage = Double(rounds.reduce(0) { $0 + $1.totalStrokes }) / Double(rounds.count)

            roundSummaryCard(round: round, average: rounds.count > 1 ? overallAverage : nil)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                MetricTile(title: "퍼트", value: "\(stats.totalPutts)",
                           caption: stats.puttsPerHole.map { String(format: "홀당 %.2f", $0) } ?? "")
                MetricTile(title: "그린 적중(GIR)", value: percent(stats.girPercent),
                           caption: "\(stats.greensInRegulation)/\(stats.girAttempts)")
                MetricTile(title: "벌타", value: "\(stats.penalties)",
                           caption: stats.penalties == 0 ? "깔끔한 라운드" : "타수에 포함")
                MetricTile(title: "파 이하 홀",
                           value: "\(stats.distribution[.eagleOrBetter, default: 0] + stats.distribution[.birdie, default: 0] + stats.distribution[.par, default: 0])",
                           caption: "\(stats.holesPlayed)홀 중")
            }
            holeByHoleCard(round: round)
            distributionCard(stats: stats)
            parAverageCard(stats: stats)
        }
    }

    /// 날짜 칩 (최근 라운드가 왼쪽)
    private func roundPicker(rounds: [Round], selectedID: UUID?) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(rounds) { round in
                    let isSelected = round.id == selectedID
                    Button {
                        withAnimation(.snappy) { selectedRoundID = round.id }
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Self.dateText(round.date))
                                .font(.system(size: 15, weight: .bold))
                            Text(round.courseName.isEmpty ? "라운드" : round.courseName)
                                .font(.footnote)
                                .lineLimit(1)
                                .opacity(0.8)
                            Text("\(round.totalStrokes)타 (\(ScoringEngine.toParText(round.toPar)))")
                                .font(.system(size: 13, weight: .heavy, design: .rounded))
                        }
                        .foregroundStyle(isSelected ? .white : Theme.ink)
                        .frame(width: 112, alignment: .leading)
                        .padding(12)
                        .background(isSelected ? Theme.green : Theme.card,
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(isSelected ? .clear : Theme.cardStroke, lineWidth: 1))
                    }
                    .buttonStyle(PressScaleStyle())
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -20) // 화면 끝까지
    }

    private func roundSummaryCard(round: Round, average: Double?) -> some View {
        let holes = round.sortedHoles
        let front = holes.prefix(9).reduce(0) { $0 + $1.strokes }
        let back = holes.dropFirst(9).reduce(0) { $0 + $1.strokes }

        return VStack(alignment: .leading, spacing: 8) {
            Text(round.courseName.isEmpty ? "라운드" : round.courseName)
                .font(.headline)
                .foregroundStyle(Theme.ink)
            Text(round.date, format: .dateTime.year().month().day().weekday(.wide))
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(round.totalStrokes)")
                    .font(.system(size: 48, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                Text(ScoringEngine.toParText(round.toPar))
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(round.toPar < 0 ? Theme.birdieText : (round.toPar > 0 ? Theme.ink : Theme.green))
                Spacer()
                if let average {
                    let delta = Double(round.totalStrokes) - average
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("내 평균 대비")
                            .font(.caption)
                            .foregroundStyle(Theme.secondary)
                        Text(abs(delta) < 0.05 ? "평균" : String(format: "%+.1f타", delta))
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(delta < 0 ? Theme.green : Theme.ink)
                    }
                }
            }
            Text(back > 0 ? "전반 \(front) · 후반 \(back) · \(round.playedHoleCount)홀" : "전반 \(front) · \(round.playedHoleCount)홀")
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .virdieCard(padding: 18)
    }

    /// 홀별 파 대비 막대 (위로 갈수록 오버, 아래는 언더)
    private func holeByHoleCard(round: Round) -> some View {
        let played = round.sortedHoles.filter { $0.strokes > 0 }
        return VStack(alignment: .leading, spacing: 12) {
            cardTitle("홀별 결과", subtitle: "파 대비")
            Chart(played, id: \.number) { hole in
                let diff = hole.strokes - hole.par
                BarMark(x: .value("홀", "\(hole.number)"),
                        y: .value("파 대비", diff == 0 ? 0.15 : Double(diff)))
                    .foregroundStyle(Theme.resultDot(diff: diff))
                    .cornerRadius(4)
                    .annotation(position: diff < 0 ? .bottom : .top, spacing: 2) {
                        Text(ScoringEngine.toParText(diff))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.secondary)
                    }
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel().font(.system(size: 10))
                }
            }
            .frame(height: 170)
        }
        .virdieCard(padding: 18)
    }

    static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        formatter.dateFormat = "yy.M.d (E)"
        return formatter.string(from: date)
    }

    // MARK: 스코어 추이

    private func trendCard(rounds: [Round]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("스코어 추이", subtitle: "최근 \(rounds.count)라운드")
            Chart(rounds) { round in
                LineMark(x: .value("날짜", round.date), y: .value("타수", round.totalStrokes))
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(Theme.green)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                PointMark(x: .value("날짜", round.date), y: .value("타수", round.totalStrokes))
                    .foregroundStyle(Theme.green)
                    .symbolSize(50)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: .dateTime.month().day())
                }
            }
            .frame(height: 180)
        }
        .virdieCard(padding: 18)
    }

    // MARK: 스코어 분포

    private func distributionCard(stats: RoundStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("스코어 분포", subtitle: "\(stats.holesPlayed)홀 기준")
            Chart(ScoreBucket.allCases, id: \.self) { bucket in
                BarMark(x: .value("결과", bucket.label),
                        y: .value("홀 수", stats.distribution[bucket, default: 0]))
                    .foregroundStyle(color(for: bucket))
                    .cornerRadius(8)
                    .annotation(position: .top) {
                        Text("\(stats.distribution[bucket, default: 0])")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.secondary)
                    }
            }
            .chartYAxis(.hidden)
            .frame(height: 170)
        }
        .virdieCard(padding: 18)
    }

    private func color(for bucket: ScoreBucket) -> Color {
        switch bucket {
        case .eagleOrBetter: return Theme.birdieText
        case .birdie: return Theme.birdie
        case .par: return Theme.green
        case .bogey: return Theme.bogey
        case .doubleOrWorse: return Theme.double
        }
    }

    // MARK: 파별 평균

    private func parAverageCard(stats: RoundStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            cardTitle("파별 평균 타수", subtitle: nil)
            HStack(spacing: 0) {
                ForEach([3, 4, 5], id: \.self) { par in
                    VStack(spacing: 4) {
                        Text(stats.averageByPar[par].map { String(format: "%.2f", $0) } ?? "–")
                            .font(.system(size: 24, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.ink)
                        Text("파 \(par)")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .virdieCard(padding: 18)
    }

    // MARK: 핸디캡 (코스 레이팅을 입력한 라운드가 있을 때만)

    @ViewBuilder
    private func handicapCard(rounds: [Round]) -> some View {
        if let index = ScoringEngine.estimatedHandicapIndex(differentials: rounds.compactMap(\.scoreDifferential)) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 2) {
                    Text("추정 핸디캡 인덱스").font(.headline).foregroundStyle(Theme.ink)
                    HelpButton("핸디캡 인덱스", "코스 레이팅·슬로프를 넣은 라운드로 계산한 실력 지수예요. 낮을수록 잘 치는 거예요. 라운드가 쌓일수록 정확해져요.", size: 18)
                }
                Text(String(format: "%.1f", index))
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.green)
                Text("WHS 공식을 단순화한 참고값입니다.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .virdieCard(padding: 18)
        }
    }

    private func cardTitle(_ title: String, subtitle: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.headline).foregroundStyle(Theme.ink)
            Spacer()
            if let subtitle {
                Text(subtitle).font(.footnote).foregroundStyle(Theme.secondary)
            }
        }
    }
}

struct MetricTile: View {
    let title: String
    let value: String
    let caption: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondary)
            Text(value)
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.ink)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(caption)
                .font(.caption)
                .foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .virdieCard(padding: 16)
    }
}

#Preview("분석") {
    StatsView()
        .modelContainer(SharedStore.preview)
}
