//
//  Theme.swift
//  Virdie iOS 앱 타깃
//
//  Figma 시안에서 뽑은 디자인 규칙(색, 모서리, 공통 컴포넌트).
//  화면마다 색을 직접 쓰지 말고 항상 Theme 값을 사용하세요.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - 색상

enum Theme {
    // 브랜드
    static let green      = Color(light: 0x22A35A, dark: 0x2BB866)
    static let greenSoft  = Color(light: 0xDCEFE2, dark: 0x1F4D31)   // 선택된 세그먼트, 화살표 버튼 배경
    static let birdie     = Color(light: 0xE8590C, dark: 0xFF8A4C)   // 버디 점, 동그라미, 효과
    static let birdieText = Color(light: 0xC2410C, dark: 0xFF8A4C)   // "버디" 글자
    static let iconGreen  = Color(.displayP3, red: 0.1195, green: 0.7105, blue: 0.1055) // 앱 아이콘 배경

    // 배경과 면
    static let background = Color(light: 0xF2F5F2, dark: 0x0E1A13)
    static let card       = Color(light: 0xFFFFFF, dark: 0x16271D)
    static let cardStroke = Color(light: 0xFFFFFF, dark: 0x2A3F31)
    static let control    = Color(light: 0xE6EBE7, dark: 0x24382B)   // − 버튼, 스테퍼 캡슐

    // 글자
    static let ink        = Color(light: 0x13261A, dark: 0xF4F7F5)
    static let secondary  = Color(light: 0x66756B, dark: 0x9FB0A5)

    // 결과 색 (홀 칩 아래 점, 스코어카드 표시)
    static let bogey      = Color(light: 0x9AA59D, dark: 0x7D8C82)
    static let double     = Color(light: 0x4B5563, dark: 0x5B6B61)
    static let penalty    = Color(light: 0xD63B3B, dark: 0xFF6B6B)   // 벌타 버튼

    static let cardRadius: CGFloat = 22

    /// 파 대비 결과 점 색
    static func resultDot(diff: Int) -> Color {
        switch diff {
        case ...(-1): return birdie
        case 0: return green
        case 1: return bogey
        default: return double
        }
    }

    /// "버디/파/보기" 글자 색
    static func resultText(diff: Int) -> Color {
        switch diff {
        case ...(-1): return birdieText
        case 0: return green
        default: return ink
        }
    }
}

// MARK: - 공통 모양

extension View {
    /// 흰 카드 (다크 모드에선 짙은 초록 카드 + 얇은 테두리)
    func virdieCard(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Theme.cardStroke, lineWidth: 1)
            )
    }
}

/// 누르면 살짝 작아지는 버튼 스타일
/// 외부 링크 모음
enum AppLinks {
    /// 개인정보처리방침 (GitHub Pages: sihunlee23/virdie-privacy 저장소. 주소를 옮기면 여기만 바꾸면 됨)
    static let privacyPolicy = URL(string: "https://sihunlee23.github.io/virdie-privacy/")!
    /// 문의 (개인정보처리방침의 책임자 이메일과 같게)
    /// 웹 스코어카드 공유 페이지 (Web/ 폴더를 배포한 주소, 끝에 / 포함). 링크는 이 주소 + "?s=공유ID"
    /// 아직 배포 전이면 nil → 앱에서 "웹 링크로 공유" 버튼이 숨겨짐
    static let shareWeb: URL? = nil
    static let support = URL(string: "mailto:support@example.com?subject=Virdie%20%EB%AC%B8%EC%9D%98")!
}

struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// 큰 원형 아이콘 버튼 (− / +)
struct CircleIconButton: View {
    let systemName: String
    var size: CGFloat = 80
    var fill: Color = Theme.control
    var foreground: Color = Theme.ink
    var glow: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.34, weight: .medium))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background(fill, in: Circle())
                .shadow(color: glow ? Theme.green.opacity(0.35) : .clear, radius: 14, y: 6)
        }
        .buttonStyle(PressScaleStyle())
    }
}

/// 캡슐 모양 스테퍼:  −  2  +
struct CapsuleStepper: View {
    let value: Int
    var range: ClosedRange<Int>
    let onChange: (Int) -> Void

    var body: some View {
        HStack(spacing: 16) {
            Button { set(value - 1) } label: {
                Image(systemName: "minus").frame(width: 22, height: 22)
            }
            .disabled(value <= range.lowerBound)

            Text("\(value)")
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(minWidth: 24)
                .contentTransition(.numericText(value: Double(value)))

            Button { set(value + 1) } label: {
                Image(systemName: "plus").frame(width: 22, height: 22)
            }
            .disabled(value >= range.upperBound)
        }
        .font(.system(size: 16, weight: .bold))
        .foregroundStyle(Theme.ink)
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(Theme.control.opacity(0.7), in: Capsule())
    }

    private func set(_ newValue: Int) {
        withAnimation(.snappy) { onChange(min(max(newValue, range.lowerBound), range.upperBound)) }
    }
}

struct PillOption<Value: Hashable> {
    let value: Value
    let label: String
}

/// 시안의 "좌측 | 안착 | 우측" 같은 선택 버튼 묶음. 선택된 항목을 다시 누르면 선택 해제(nil).
struct PillSegment<Value: Hashable>: View {
    let options: [PillOption<Value>]
    let selection: Value?
    var allowsDeselect = true
    let onSelect: (Value?) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isSelected = option.value == selection
                Button {
                    withAnimation(.snappy) {
                        onSelect(isSelected && allowsDeselect ? nil : option.value)
                    }
                } label: {
                    Text(option.label)
                        .font(.system(size: 14, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? Theme.green : Theme.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.greenSoft)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.control.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Virdie 워드마크 로고 ("Virdie" 글자 + 주황 깃발) — 앱 아이콘을 뺀 모든 곳의 로고
/// - auto: 라이트 모드는 초록 글씨, 다크 모드는 흰 글씨 (에셋 VirdieWordmark)
/// - white / green: 배경과 상관없이 고정 (다이내믹 아일랜드처럼 항상 검은 곳은 white)
/// 원본: Branding/Virdie_logo_green.af → SVG (벡터, 가로:세로 ≈ 3.45:1, 배경 투명)
struct VirdieWordmark: View {
    enum Style { case auto, white, green }

    var height: CGFloat = 24
    var style: Style = .auto

    static let aspectRatio: CGFloat = 1851.0 / 537.0

    var body: some View {
        Image(assetName)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: height * Self.aspectRatio, height: height)
            .accessibilityLabel("Virdie")
    }

    private var assetName: String {
        switch style {
        case .auto: "VirdieWordmark"
        case .white: "VirdieWordmarkWhite"
        case .green: "VirdieWordmarkGreen"
        }
    }
}

/// (이전 로고) 초록 배지 + v + 깃발 — 지금은 쓰지 않음. 앱 아이콘(VirdieICON.icon)과 같은 디자인
/// - badge: 초록 둥근 사각형 + 흰색 필기체 v + 주황 깃발 (기본, 앱 아이콘과 동일)
/// - mark: 배경 없이 초록 v + 주황 깃발 (밝은 배경 위에 작게 쓸 때)
struct VirdieLogo: View {
    enum Style { case badge, mark }

    var size: CGFloat = 30
    var style: Style = .badge

    var body: some View {
        ZStack {
            if style == .badge {
                RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                    .fill(Theme.iconGreen)
            }
            Canvas { context, canvasSize in
                let scale = canvasSize.width / 1024

                if style == .mark {
                    // 배경이 없으니 그림을 확대해 칸을 채움
                    let zoom: CGFloat = 1024 / 700
                    context.translateBy(x: 512 * scale, y: 512 * scale)
                    context.scaleBy(x: zoom, y: zoom)
                    context.translateBy(x: -556 * scale, y: -515 * scale)
                }

                // Icon Composer 레이어 위치와 동일: v (21, 15), 깃발 (110, -18.66)
                func place(_ path: Path, dx: CGFloat, dy: CGFloat) -> Path {
                    let t = CGAffineTransform(scaleX: scale, y: scale)
                        .translatedBy(x: 512 + dx, y: 512 + dy)
                        .scaledBy(x: 0.9, y: 0.9)
                        .translatedBy(x: -530, y: -520)
                    return path.applying(t)
                }

                var v = Path()
                v.move(to: CGPoint(x: 228, y: 452))
                v.addCurve(to: CGPoint(x: 352, y: 436), control1: CGPoint(x: 250, y: 372), control2: CGPoint(x: 336, y: 360))
                v.addCurve(to: CGPoint(x: 448, y: 712), control1: CGPoint(x: 372, y: 532), control2: CGPoint(x: 392, y: 660))
                v.addCurve(to: CGPoint(x: 598, y: 590), control1: CGPoint(x: 500, y: 760), control2: CGPoint(x: 560, y: 700))
                v.addCurve(to: CGPoint(x: 676, y: 300), control1: CGPoint(x: 628, y: 500), control2: CGPoint(x: 650, y: 400))

                var flag = Path()
                flag.move(to: CGPoint(x: 684, y: 288))
                flag.addCurve(to: CGPoint(x: 846, y: 282), control1: CGPoint(x: 740, y: 262), control2: CGPoint(x: 790, y: 300))
                flag.addCurve(to: CGPoint(x: 850, y: 392), control1: CGPoint(x: 830, y: 330), control2: CGPoint(x: 836, y: 360))
                flag.addCurve(to: CGPoint(x: 690, y: 392), control1: CGPoint(x: 790, y: 408), control2: CGPoint(x: 744, y: 372))
                flag.closeSubpath()

                let vColor: Color = style == .badge ? .white : Theme.green
                context.stroke(place(v, dx: 21, dy: 15), with: .color(vColor),
                               style: StrokeStyle(lineWidth: 156 * 0.9 * scale, lineCap: .round, lineJoin: .round))

                let flagPath = place(flag, dx: 110, dy: -18.66)
                let flagColor = Color(red: 1.0, green: 0.478, blue: 0.2) // #FF7A33 (아이콘과 동일)
                context.fill(flagPath, with: .color(flagColor))
                context.stroke(flagPath, with: .color(flagColor),
                               style: StrokeStyle(lineWidth: 22 * 0.9 * scale, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Virdie")
    }
}

// MARK: - 라이트/다크 색 도우미

extension Color {
    /// 라이트/다크 모드별 색 (0xRRGGBB)
    init(light: UInt32, dark: UInt32) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
        #elseif canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light)
        })
        #endif
    }
}

#if canImport(UIKit)
private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
#elseif canImport(AppKit)
private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
#endif
