//
//  ScoreWidget.swift
//  Virdie — Widget Extension 타깃 (iOS 17+)
//
//  홈 화면 위젯에서 −/+ 버튼으로 현재 홀 타수를 입력합니다.
//  이 타깃에 함께 포함할 파일:
//    Shared/ScoringEngine, Models, SharedStore, ScoreIntents, RoundHooks, RoundActivityAttributes
//    iOS/Theme.swift (색상·로고)
//  (WatchSync.swift는 넣지 않습니다)
//

import AppIntents
import SwiftData
import SwiftUI
import WidgetKit

// MARK: - 타임라인

struct HoleSnapshot {
    var courseName: String
    var holeNumber: Int
    var holeCount: Int
    var par: Int
    var strokes: Int
    var putts: Int
    var totalStrokes: Int
    var toPar: Int
    var isFirstHole: Bool
    var isLastHole: Bool

    init(round: Round) {
        let hole = round.currentHole
        courseName = round.courseName
        holeNumber = hole?.number ?? 1
        holeCount = round.sortedHoles.count
        par = hole?.par ?? 4
        strokes = hole?.strokes ?? 0
        putts = hole?.putts ?? 0
        totalStrokes = round.totalStrokes
        toPar = round.toPar
        isFirstHole = round.currentHoleIndex == 0
        isLastHole = round.currentHoleIndex >= round.sortedHoles.count - 1
    }

    init(courseName: String, holeNumber: Int, par: Int, strokes: Int, putts: Int,
         totalStrokes: Int, toPar: Int) {
        self.courseName = courseName
        self.holeNumber = holeNumber
        self.holeCount = 18
        self.par = par
        self.strokes = strokes
        self.putts = putts
        self.totalStrokes = totalStrokes
        self.toPar = toPar
        self.isFirstHole = holeNumber == 1
        self.isLastHole = holeNumber == 18
    }

    var diff: Int { strokes - par }

    static let sample = HoleSnapshot(courseName: "Virdie 컨트리클럽", holeNumber: 7, par: 4,
                                     strokes: 4, putts: 2, totalStrokes: 31, toPar: 4)
    static let birdieSample = HoleSnapshot(courseName: "Virdie 컨트리클럽", holeNumber: 7, par: 4,
                                           strokes: 3, putts: 1, totalStrokes: 30, toPar: 3)
}

struct ScoreEntry: TimelineEntry {
    let date: Date
    let snapshot: HoleSnapshot?
}

struct ScoreProvider: TimelineProvider {
    func placeholder(in context: Context) -> ScoreEntry {
        ScoreEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (ScoreEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : currentEntry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScoreEntry>) -> Void) {
        // 시간에 따라 바뀌는 값이 없으므로 .never — 버튼(인텐트) 실행이나 앱의 reloadAllTimelines로 갱신
        completion(Timeline(entries: [currentEntry()], policy: .never))
    }

    private func currentEntry() -> ScoreEntry {
        let context = ModelContext(SharedStore.container)
        let round = try? RoundRepository.activeRound(in: context)
        return ScoreEntry(date: .now, snapshot: round.map(HoleSnapshot.init(round:)))
    }
}

// MARK: - 뷰

struct ScoreWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ScoreEntry

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                switch family {
                case .systemLarge: LargeScoreView(s: snapshot)
                case .systemMedium: MediumScoreView(s: snapshot)
                default: SmallScoreView(s: snapshot)
                }
            } else {
                EmptyWidgetView()
            }
        }
        .containerBackground(Theme.background, for: .widget)
    }
}

/// 위젯용 원형 버튼 (−/+)
private struct WidgetCircleButton<I: AppIntent>: View {
    let intent: I
    let systemName: String
    var size: CGFloat = 40
    var primary = false

    var body: some View {
        Button(intent: intent) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(primary ? Color.white : Theme.ink)
                .frame(width: size, height: size)
                .background(primary ? Theme.green : Theme.control, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

private struct ResultLabel: View {
    let s: HoleSnapshot
    var size: CGFloat = 13

    var body: some View {
        Text(s.strokes > 0 ? ScoringEngine.termLabel(strokes: s.strokes, par: s.par) : "시작 전")
            .font(.system(size: size, weight: .heavy))
            .foregroundStyle(s.strokes > 0 ? Theme.resultText(diff: s.diff) : Theme.secondary)
    }
}

private struct SmallScoreView: View {
    let s: HoleSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                VirdieWordmark(height: 14)
                Text("\(s.holeNumber)번 홀")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                Text("파 \(s.par)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
            }
            HStack(spacing: 6) {
                VStack(spacing: 0) {
                    Text(s.strokes > 0 ? "\(s.strokes)" : "–")
                        .font(.system(size: 50, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText(value: Double(s.strokes)))
                    ResultLabel(s: s, size: 12)
                }
                .frame(maxWidth: .infinity)
                // 큰 버튼을 세로로 — 엄지로 누르기 쉽게
                VStack(spacing: 8) {
                    WidgetCircleButton(intent: AdjustStrokesIntent(delta: 1), systemName: "plus", size: 56, primary: true)
                    WidgetCircleButton(intent: AdjustStrokesIntent(delta: -1), systemName: "minus", size: 44)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}

private struct MediumScoreView: View {
    let s: HoleSnapshot

    var body: some View {
        HStack(spacing: 10) {
            // 왼쪽: 홀 정보와 합계
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    VirdieWordmark(height: 15)
                    Text(s.courseName)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Text("\(s.holeNumber)번 홀")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Theme.ink)
                Text("파 \(s.par) · 퍼트 \(s.putts)")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
                Text("합계 \(s.totalStrokes) (\(ScoringEngine.toParText(s.toPar)))")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 6) {
                    navButton(MoveHoleIntent(delta: -1), "chevron.left", disabled: s.isFirstHole)
                    navButton(MoveHoleIntent(delta: 1), "chevron.right", disabled: s.isLastHole)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // 가운데: 큰 타수
            VStack(spacing: 0) {
                Text(s.strokes > 0 ? "\(s.strokes)" : "–")
                    .font(.system(size: 60, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText(value: Double(s.strokes)))
                ResultLabel(s: s, size: 13)
            }
            .frame(width: 76)

            // 오른쪽: 큰 +/− 버튼
            VStack(spacing: 10) {
                WidgetCircleButton(intent: AdjustStrokesIntent(delta: 1), systemName: "plus", size: 62, primary: true)
                WidgetCircleButton(intent: AdjustStrokesIntent(delta: -1), systemName: "minus", size: 50)
            }
        }
    }
}

private struct LargeScoreView: View {
    let s: HoleSnapshot

    var body: some View {
        VStack(spacing: 12) {
            // 상단: 골프장, 홀 정보
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        VirdieWordmark(height: 17)
                        Text(s.courseName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                    }
                    Text("\(s.holeNumber)번 홀 · 파 \(s.par)")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Theme.ink)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("합계 \(s.totalStrokes)")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Text(ScoringEngine.toParText(s.toPar))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                }
            }

            Spacer(minLength: 0)

            // 가운데: 아주 큰 − 타수 +
            HStack {
                WidgetCircleButton(intent: AdjustStrokesIntent(delta: -1), systemName: "minus", size: 76)
                Spacer(minLength: 0)
                VStack(spacing: 0) {
                    Text(s.strokes > 0 ? "\(s.strokes)" : "–")
                        .font(.system(size: 96, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText(value: Double(s.strokes)))
                    ResultLabel(s: s, size: 17)
                }
                Spacer(minLength: 0)
                WidgetCircleButton(intent: AdjustStrokesIntent(delta: 1), systemName: "plus", size: 88, primary: true)
            }

            Spacer(minLength: 0)

            // 하단: 퍼트와 홀 이동
            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Text("퍼트")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    WidgetCircleButton(intent: AdjustPuttsIntent(delta: -1), systemName: "minus", size: 34)
                    Text("\(s.putts)")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.ink)
                        .frame(minWidth: 18)
                    WidgetCircleButton(intent: AdjustPuttsIntent(delta: 1), systemName: "plus", size: 34)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Theme.card, in: Capsule())

                Spacer(minLength: 0)

                navButton(MoveHoleIntent(delta: -1), "chevron.left", disabled: s.isFirstHole, size: 44)
                navButton(MoveHoleIntent(delta: 1), "chevron.right", disabled: s.isLastHole, size: 44)
            }
        }
    }
}

/// 홀 이동 버튼 (중간·큰 위젯 공통)
@MainActor
private func navButton(_ intent: MoveHoleIntent, _ name: String, disabled: Bool, size: CGFloat = 30) -> some View {
    Button(intent: intent) {
        Image(systemName: name)
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(Theme.green)
            .frame(width: size, height: size)
            .background(Theme.greenSoft, in: Circle())
    }
    .buttonStyle(.plain)
    .disabled(disabled)
    .opacity(disabled ? 0.4 : 1)
}

private struct EmptyWidgetView: View {
    var body: some View {
        VStack(spacing: 8) {
            VirdieWordmark(height: 30)
            Text("진행 중인 라운드가 없어요")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
            Text("탭해서 시작")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.green)
        }
        .widgetURL(URL(string: "virdie://new-round"))
    }
}

// MARK: - 위젯 정의

struct ScoreWidget: Widget {
    let kind = "VirdieScoreWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ScoreProvider()) { entry in
            ScoreWidgetView(entry: entry)
        }
        .configurationDisplayName("Virdie 타수 입력")
        .description("홈 화면에서 바로 현재 홀 타수를 기록합니다.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct VirdieWidgetBundle: WidgetBundle {
    var body: some Widget {
        ScoreWidget()
        RoundLiveActivity()
    }
}

#Preview("작은 위젯", as: .systemSmall) {
    ScoreWidget()
} timeline: {
    ScoreEntry(date: .now, snapshot: .sample)
    ScoreEntry(date: .now, snapshot: .birdieSample)
    ScoreEntry(date: .now, snapshot: nil)
}

#Preview("중간 위젯", as: .systemMedium) {
    ScoreWidget()
} timeline: {
    ScoreEntry(date: .now, snapshot: .sample)
    ScoreEntry(date: .now, snapshot: .birdieSample)
}

#Preview("큰 위젯", as: .systemLarge) {
    ScoreWidget()
} timeline: {
    ScoreEntry(date: .now, snapshot: .sample)
    ScoreEntry(date: .now, snapshot: .birdieSample)
}
