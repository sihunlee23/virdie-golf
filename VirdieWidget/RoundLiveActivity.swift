//
//  RoundLiveActivity.swift
//  Virdie — Widget Extension 타깃
//
//  잠금 화면 배너와 다이나믹 아일랜드 화면. 버튼은 앱 인텐트를 실행합니다.
//

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct RoundLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RoundActivityAttributes.self) { context in
            LockScreenActivityView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Theme.background)
                .activitySystemActionForegroundColor(Theme.green)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(state.holeNumber)번 홀")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                        Text("파 \(state.par) · 퍼트 \(state.putts)")
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("합계 \(state.totalStrokes)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                        Text(ScoringEngine.toParText(state.toPar))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 0) {
                        Text(state.strokes > 0 ? "\(state.strokes)" : "–")
                            .font(.system(size: 40, weight: .heavy, design: .rounded))
                            .foregroundStyle(.white)
                            .contentTransition(.numericText(value: Double(state.strokes)))
                        ActivityResultLabel(state: state, onDark: true)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        ActivityButton(intent: MoveHoleIntent(delta: -1), systemName: "chevron.left",
                                       style: .nav, disabled: state.isFirstHole)
                        ActivityButton(intent: AdjustStrokesIntent(delta: -1), systemName: "minus", style: .secondaryDark)
                        ActivityButton(intent: AdjustStrokesIntent(delta: 1), systemName: "plus", style: .primary)
                        ActivityButton(intent: MoveHoleIntent(delta: 1), systemName: "chevron.right",
                                       style: .nav, disabled: state.isLastHole)
                    }
                    .padding(.top, 6)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    VirdieWordmark(height: 11, style: .white)   // 다이내믹 아일랜드는 항상 검은 배경
                    Text("\(state.holeNumber)H")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            } compactTrailing: {
                Text(state.strokes > 0 ? "\(state.strokes)" : "–")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(state.strokes > 0 && state.diff < 0 ? Theme.birdie : Color.white)
                    .contentTransition(.numericText(value: Double(state.strokes)))
            } minimal: {
                Text(state.strokes > 0 ? "\(state.strokes)" : "–")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.green)
            }
            .widgetURL(URL(string: "virdie://play"))
            .keylineTint(Theme.green)
        }
    }
}

// MARK: - 잠금 화면

private struct LockScreenActivityView: View {
    let attributes: RoundActivityAttributes
    let state: RoundActivityAttributes.ContentState

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    VirdieWordmark(height: 16)
                    Text(attributes.courseName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Text("\(state.holeNumber)번 홀 · 파 \(state.par)")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.ink)
                HStack(spacing: 4) {
                    Text("합계 \(state.totalStrokes)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Text("(\(ScoringEngine.toParText(state.toPar)))")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondary)
                }
                HStack(spacing: 8) {
                    ActivityButton(intent: MoveHoleIntent(delta: -1), systemName: "chevron.left",
                                   style: .nav, disabled: state.isFirstHole)
                    ActivityButton(intent: MoveHoleIntent(delta: 1), systemName: "chevron.right",
                                   style: .nav, disabled: state.isLastHole)
                }
                .padding(.top, 2)
            }

            Spacer(minLength: 0)

            VStack(spacing: 4) {
                Text(state.strokes > 0 ? "\(state.strokes)" : "–")
                    .font(.system(size: 50, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.numericText(value: Double(state.strokes)))
                ActivityResultLabel(state: state, onDark: false)
            }

            VStack(spacing: 10) {
                ActivityButton(intent: AdjustStrokesIntent(delta: 1), systemName: "plus", style: .primary)
                ActivityButton(intent: AdjustStrokesIntent(delta: -1), systemName: "minus", style: .secondary)
            }
        }
        .padding(16)
    }
}

// MARK: - 공통 조각

private struct ActivityResultLabel: View {
    let state: RoundActivityAttributes.ContentState
    let onDark: Bool

    var body: some View {
        Text(state.strokes > 0 ? ScoringEngine.termLabel(strokes: state.strokes, par: state.par) : "시작 전")
            .font(.system(size: 13, weight: .heavy))
            .foregroundStyle(color)
    }

    private var color: Color {
        guard state.strokes > 0 else { return onDark ? .white.opacity(0.6) : Theme.secondary }
        if state.diff < 0 { return Theme.birdie }
        if state.diff == 0 { return Theme.green }
        return onDark ? .white : Theme.ink
    }
}

private struct ActivityButton<I: AppIntent>: View {
    enum Style { case primary, secondary, secondaryDark, nav }

    let intent: I
    let systemName: String
    var style: Style
    var disabled = false

    var body: some View {
        Button(intent: intent) {
            Image(systemName: systemName)
                .font(.system(size: style == .nav ? 13 : 18, weight: .bold))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background(background, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }

    private var size: CGFloat { style == .nav ? 32 : 44 }

    private var foreground: Color {
        switch style {
        case .primary: return .white
        case .secondary: return Theme.ink
        case .secondaryDark: return .white
        case .nav: return Theme.green
        }
    }

    private var background: Color {
        switch style {
        case .primary: return Theme.green
        case .secondary: return Theme.control
        case .secondaryDark: return .white.opacity(0.18)
        case .nav: return Theme.greenSoft
        }
    }
}

// MARK: - 미리보기

#Preview("잠금 화면", as: .content, using: RoundActivityAttributes(roundID: UUID(), courseName: "Virdie 컨트리클럽")) {
    RoundLiveActivity()
} contentStates: {
    RoundActivityAttributes.ContentState.sample
    RoundActivityAttributes.ContentState.birdieSample
}

#Preview("다이나믹 아일랜드", as: .dynamicIsland(.expanded),
         using: RoundActivityAttributes(roundID: UUID(), courseName: "Virdie 컨트리클럽")) {
    RoundLiveActivity()
} contentStates: {
    RoundActivityAttributes.ContentState.sample
}

#Preview("아일랜드 축소", as: .dynamicIsland(.compact),
         using: RoundActivityAttributes(roundID: UUID(), courseName: "Virdie 컨트리클럽")) {
    RoundLiveActivity()
} contentStates: {
    RoundActivityAttributes.ContentState.birdieSample
}
