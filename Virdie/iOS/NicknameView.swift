//
//  NicknameView.swift
//  Virdie iOS 앱 타깃 — 처음 실행 시 닉네임 설정 (홈 화면에서 다시 바꿀 수도 있음)
//

import SwiftUI

struct NicknameView: View {
    /// true: 처음 실행 화면 (건너뛸 수 없음) / false: 닉네임 변경
    var isOnboarding: Bool
    var onDone: () -> Void = {}

    @AppStorage("virdie.myName") private var savedName = ""
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @FocusState private var focused: Bool
    static let maxLength = 12

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }
    private var canSave: Bool { !trimmed.isEmpty && trimmed != "나" }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 22) {
                Spacer(minLength: 20)

                VirdieWordmark(height: 60)

                VStack(spacing: 8) {
                    Text(isOnboarding ? "Virdie에 오신 걸 환영해요" : "닉네임 변경")
                        .font(.system(size: 26, weight: .heavy))
                        .foregroundStyle(Theme.ink)
                    Text("동반자와 같이 기록할 때 보여질 이름이에요.\n나중에 홈 화면에서 바꿀 수 있어요.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 10) {
                        Image(systemName: "person.fill")
                            .foregroundStyle(Theme.green)
                        TextField("닉네임", text: $name)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(Theme.ink)
                            .focused($focused)
                            .submitLabel(.done)
                            .onSubmit(save)
                            .onChange(of: name) {
                                if name.count > Self.maxLength { name = String(name.prefix(Self.maxLength)) }
                            }
                    }
                    .padding(16)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(focused ? Theme.green : Theme.cardStroke, lineWidth: focused ? 2 : 1)
                    )
                    Text("\(name.count)/\(Self.maxLength)")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                .padding(.horizontal, 4)

                Spacer()

                Button(action: save) {
                    Text(isOnboarding ? "시작하기" : "저장")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(canSave ? Theme.green : Theme.secondary.opacity(0.4), in: Capsule())
                }
                .buttonStyle(PressScaleStyle())
                .disabled(!canSave)

                if !isOnboarding {
                    Button("취소") { dismiss() }
                        .font(.subheadline.weight(.semibold))
                        .tint(Theme.green)
                }

                Link("개인정보처리방침", destination: AppLinks.privacyPolicy)
                    .font(.footnote)
                    .tint(Theme.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .interactiveDismissDisabled(isOnboarding)
        .onAppear {
            name = savedName
            focused = true
        }
    }

    private func save() {
        guard canSave else { return }
        savedName = trimmed
        onDone()
        dismiss()
    }
}

#Preview("처음 실행") {
    NicknameView(isOnboarding: true)
}
