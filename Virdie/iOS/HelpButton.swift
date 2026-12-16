//
//  HelpButton.swift
//  Virdie iOS 앱 타깃 — 헷갈리기 쉬운 기능 옆의 작은 "?" 버튼
//
//  누르면 말풍선(아이폰에서도 팝오버)으로 짧은 설명이 뜹니다. 바깥을 누르면 닫힘.
//    HelpButton("직전 샷", "…설명…")
//

import SwiftUI

struct HelpButton: View {
    let title: String
    let message: String
    var size: CGFloat = 20
    @State private var isShown = false

    init(_ title: String, _ message: String, size: CGFloat = 20) {
        self.title = title
        self.message = message
        self.size = size
    }

    var body: some View {
        Button { isShown = true } label: {
            Image(systemName: "questionmark")
                .font(.system(size: size * 0.55, weight: .heavy))
                .foregroundStyle(Theme.green)
                .frame(width: size, height: size)
                .background(Theme.greenSoft, in: Circle())
                .overlay(Circle().strokeBorder(Theme.green.opacity(0.35), lineWidth: 1))
                // 누르기 쉽게 터치 영역은 넉넉히
                .frame(width: max(size, 32), height: max(size, 32))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) 도움말")
        .popover(isPresented: $isShown, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Label(title, systemImage: "lightbulb.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.green)
                Text(message)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .frame(width: 300, alignment: .leading)
            .presentationCompactAdaptation(.popover)
        }
    }
}
