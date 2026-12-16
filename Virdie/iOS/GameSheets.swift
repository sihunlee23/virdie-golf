//
//  GameSheets.swift
//  Virdie iOS 앱 타깃 — 동반자 입력, 초대코드 공유, 초대코드로 참가
//

import CoreImage.CIFilterBuiltins
import SwiftData
import SwiftUI

// MARK: - 플레이 화면: 동반자 타수

/// 현재 홀에서 동반자들의 타수를 빠르게 입력하는 카드
struct CompanionStrip: View {
    @Environment(\.modelContext) private var context
    let round: Round

    var body: some View {
        let index = round.currentHoleIndex
        let par = round.currentHole?.par ?? 4
        let pars = round.pars

        VStack(spacing: 0) {
            HStack {
                Text("동반자")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.secondary)
                HelpButton("동반자 타수",
                           round.isSharedGame
                           ? "📱 표시가 있는 사람은 자기 Virdie 앱으로 직접 기록해요. 공정하게 본인만 고칠 수 있어요(🔒). 앱이 없는 동반자는 라운드를 만든 사람이 대신 기록해요."
                           : "앱이 없는 동반자의 타수를 − / + 로 대신 기록해요. 스코어카드에서 순위를 볼 수 있어요.",
                           size: 18)
                Spacer()
                if round.isSharedGame {
                    Label("실시간 공유 중", systemImage: "dot.radiowaves.left.and.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.green)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 4)

            // 같이 기록 잠금 규칙을 항상 보이게 (숨은 규칙 → 범례)
            if round.isSharedGame && round.sortedCompanions.contains(where: \.isRemoteUser) {
                HStack(spacing: 10) {
                    Label("본인 앱으로 기록", systemImage: "iphone")
                    Label("본인만 수정", systemImage: "lock.fill")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 18)
                .padding(.bottom, 4)
            }

            ForEach(round.sortedCompanions) { companion in
                Divider().padding(.leading, 18)
                let strokes = companion.strokes(at: index)
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(companion.name)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                            if companion.isRemoteUser {
                                Image(systemName: "iphone")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.green)
                                    .accessibilityLabel("본인이 직접 기록")
                            }
                        }
                        Text("합계 \(companion.totalStrokes) (\(ScoringEngine.toParText(companion.toPar(pars: pars))))")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                    if strokes > 0 {
                        Text(ScoringEngine.termLabel(strokes: strokes, par: par))
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Theme.resultText(diff: strokes - par))
                    }
                    if round.canEdit(companion) {
                        CapsuleStepper(value: strokes, range: 0...Round.maxStrokesPerHole) {
                            companion.setStrokes($0, at: index)
                            RoundSync.commit(round, in: context)
                        }
                    } else {
                        if companion.isRemoteUser {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                                .accessibilityLabel("본인만 수정 가능")
                        }
                        Text(strokes > 0 ? "\(strokes)" : "–")
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.ink)
                            .frame(minWidth: 60)
                            .contentTransition(.numericText(value: Double(strokes)))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            }
        }
        .padding(.bottom, 4)
        .virdieCard(padding: 0)
    }
}

// MARK: - 새 라운드: 내 이름 + 동반자 이름

struct CompanionNamesCard: View {
    @Binding var myName: String
    @Binding var names: [String]
    var isSharing = false
    static let maxCompanions = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("함께 치는 사람")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                HelpButton("함께 치는 사람",
                           isSharing
                           ? "여기에는 Virdie 앱이 없는 일행만 넣어 주세요. 앱이 있는 일행은 초대코드로 참가하면 각자 기록해요."
                           : "넣은 사람의 타수를 내 휴대폰에서 같이 기록할 수 있어요. 비워 두면 내 기록만 해요.")
                Spacer()
                Text("\(names.count + 1)명")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.green)
            }
            nameField(text: $myName, placeholder: isSharing ? "내 닉네임" : "내 이름", isMe: true)
            if isSharing && needsNickname {
                Label("같이 치기에서는 이 닉네임이 동반자 화면에 보여요", systemImage: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.birdieText)
            }
            ForEach(names.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    nameField(text: safeName(index), placeholder: "동반자 \(index + 1)", isMe: false)
                    Button {
                        withAnimation(.snappy) { _ = names.remove(at: index) }
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(Theme.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("동반자 삭제")
                }
            }
            if names.count < Self.maxCompanions {
                Button {
                    withAnimation(.snappy) { names.append("") }
                } label: {
                    Label("동반자 추가", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.green)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.greenSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Text("노캐디 라운드에서 동반자 타수까지 한 휴대폰으로 기록할 수 있어요.")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
        }
        .virdieCard(padding: 18)
    }

    private var needsNickname: Bool {
        let trimmed = myName.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty || trimmed == "나"
    }

    /// 삭제 애니메이션 중 사라진 칸을 읽어도 안전한 바인딩
    private func safeName(_ index: Int) -> Binding<String> {
        Binding(
            get: { names.indices.contains(index) ? names[index] : "" },
            set: { if names.indices.contains(index) { names[index] = $0 } }
        )
    }

    private func nameField(text: Binding<String>, placeholder: String, isMe: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isMe ? "person.fill" : "person")
                .foregroundStyle(isMe ? Theme.green : Theme.secondary)
                .frame(width: 20)
            TextField(placeholder, text: text)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.ink)
        }
        .padding(12)
        .background(Theme.control.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - 초대코드 공유 (리더)

struct InviteSheet: View {
    let round: Round
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let code = round.inviteCode {
                        Text("동반자에게 이 코드를 보내 주세요")
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                        Text(spaced(code))
                            .font(.system(size: 44, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.green)
                            .textSelection(.enabled)
                        if let qr = qrImage(for: joinURL(code)) {
                            qr
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 200, height: 200)
                                .padding(14)
                                .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            Text("옆 사람은 아이폰 카메라로 찍으면 바로 참가할 수 있어요")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                                .multilineTextAlignment(.center)
                        }
                        ShareLink(item: shareText(code)) {
                            Label("카카오톡 등으로 보내기", systemImage: "square.and.arrow.up")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(Theme.green, in: Capsule())
                        }
                        Text("받은 사람은 Virdie 앱 홈에서 \"초대코드로 참가\"를 누르고 코드를 입력하면 돼요.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                            .multilineTextAlignment(.center)
                    } else {
                        ProgressView("초대코드를 만드는 중…")
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle("같이 치기 초대")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { dismiss() }.tint(Theme.green)
                }
            }
        }
    }

    private func spaced(_ code: String) -> String { code.map(String.init).joined(separator: " ") }
    private func joinURL(_ code: String) -> String { "virdie://join?code=\(code)" }
    private func shareText(_ code: String) -> String {
        "⛳️ Virdie로 같이 기록해요!\n초대코드: \(code)\nVirdie 앱 홈 > 초대코드로 참가에서 입력해 주세요.\n\(joinURL(code))"
    }

    private func qrImage(for text: String) -> Image? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return Image(decorative: cg, scale: 1)
    }
}

// MARK: - 초대코드로 참가

struct JoinGameSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var code: String
    @State private var name = ""
    @AppStorage("virdie.myName") private var savedName = ""
    @State private var isJoining = false
    @State private var errorText: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("초대코드")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        TextField("예: VD7K2Q", text: $code)
                            .font(.system(size: 28, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.green)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .focused($focused)
                            .padding(14)
                            .background(Theme.control.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .onChange(of: code) { code = String(code.uppercased().filter { !$0.isWhitespace }.prefix(6)) }
                    }
                    .virdieCard(padding: 18)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("내 이름")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        TextField("동반자들에게 보일 이름", text: $name)
                            .font(.system(size: 18, weight: .semibold))
                            .padding(14)
                            .background(Theme.control.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .virdieCard(padding: 18)

                    if let errorText {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Theme.birdieText)
                    }
                    if !FirebaseSync.isAvailable {
                        Label("같이 치기 서버가 아직 연결되지 않았어요.", systemImage: "wifi.slash")
                            .font(.subheadline)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) {
                Button(action: join) {
                    Group {
                        if isJoining { ProgressView().tint(.white) } else { Label("참가하기", systemImage: "person.2.fill") }
                    }
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(canJoin ? Theme.green : Theme.secondary.opacity(0.5), in: Capsule())
                }
                .buttonStyle(PressScaleStyle())
                .disabled(!canJoin || isJoining)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .navigationTitle("초대코드로 참가")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }.tint(Theme.green)
                }
            }
            .onAppear {
                focused = code.isEmpty
                if name.isEmpty { name = savedName }
            }
        }
    }

    private var canJoin: Bool {
        code.count == 6 && !name.trimmingCharacters(in: .whitespaces).isEmpty && FirebaseSync.isAvailable
    }

    private func join() {
        errorText = nil
        isJoining = true
        Task {
            do {
                let trimmed = name.trimmingCharacters(in: .whitespaces)
                let round = try await FirebaseSync.shared.joinGame(code: code, name: trimmed)
                savedName = trimmed
                RoundHooks.onChange?(round)
                dismiss()
            } catch {
                errorText = (error as? LocalizedError)?.errorDescription ?? "참가하지 못했어요. 인터넷 연결을 확인해 주세요."
            }
            isJoining = false
        }
    }
}
