//
//  CoursePickerSheet.swift
//  Virdie iOS 앱 타깃 — 골프장 고르기 (검색 + 내 코스)
//

import SwiftUI

struct CoursePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    let onPick: (GolfClub) -> Void

    private var catalog: CourseCatalog { .shared }

    var body: some View {
        let results = catalog.search(query)
        let mine = results.filter { $0.isMine == true }
        let others = results.filter { $0.isMine != true }
        let regions = Dictionary(grouping: others) { $0.region ?? "기타" }

        NavigationStack {
            List {
                if results.isEmpty {
                    ContentUnavailableView(
                        "찾는 골프장이 없어요",
                        systemImage: "magnifyingglass",
                        description: Text("이름을 직접 입력하고 파를 채운 뒤 '이 골프장 저장'을 켜면 다음부터 자동으로 채워져요.")
                    )
                    .listRowBackground(Color.clear)
                }
                if !mine.isEmpty {
                    Section("내가 저장한 코스") {
                        ForEach(mine) { club in row(club) }
                            .onDelete { offsets in
                                offsets.map { mine[$0] }.forEach(catalog.deleteMine)
                            }
                    }
                }
                ForEach(regions.keys.sorted(), id: \.self) { region in
                    Section(region) {
                        ForEach(regions[region]!.sorted { $0.name < $1.name }) { club in row(club) }
                    }
                }
            }
            .searchable(text: $query, prompt: "골프장 이름 검색")
            .navigationTitle("골프장 선택")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("닫기") { dismiss() }.tint(Theme.green)
                }
            }
        }
    }

    private func row(_ club: GolfClub) -> some View {
        Button {
            onPick(club)
            dismiss()
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(club.name)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        if club.needsCheck {
                            Text("확인 전")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Theme.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .overlay(Capsule().strokeBorder(Theme.secondary.opacity(0.5), lineWidth: 1))
                                .accessibilityLabel("코스 정보 확인 전")
                        }
                    }
                    Text(club.nines.map(\.name).joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                Spacer()
                Text("\(club.holeCount)홀")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.green)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Theme.greenSoft, in: Capsule())
            }
        }
    }
}

/// 새 라운드 화면의 "골프장" 카드
struct CourseSelectCard: View {
    @Binding var courseName: String
    @Binding var club: GolfClub?
    @Binding var frontNine: Int
    @Binding var backNine: Int
    @Binding var saveAsMine: Bool
    let onLayoutChange: () -> Void

    @State private var isLocating = false
    @State private var message: String?
    @State private var showPicker = false
    @State private var didAutoLocate = false
    /// 위치 찾기를 시작할 때마다 1씩 증가 → 취소·시간 초과된 이전 찾기 결과는 무시
    @State private var locateID = 0
    /// 이 시간(초) 안에 못 찾으면 멈추고 직접 고르게 함
    private let locateTimeout: Double = 8
    /// 목록에서 고른 골프장 (목록 창이 닫힌 뒤 확인 창을 띄움)
    @State private var pendingPick: GolfClub?
    /// 정보 확인 창
    @State private var confirming: CourseConfirmRequest?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("골프장")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if isLocating {
                    ProgressView().controlSize(.small)
                    Text("위치 확인 중…")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                    Button { cancelLocate() } label: {
                        Text("취소")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Theme.green)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.greenSoft, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            TextField("예: Virdie 컨트리클럽", text: $courseName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .padding(14)
                .background(Theme.control.opacity(0.6),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .submitLabel(.done)
                .onChange(of: courseName) { _, newValue in
                    // 이름을 직접 고치면 선택한 골프장 연결을 풂
                    if let club, !newValue.hasPrefix(club.name) { self.club = nil }
                    // 직접 입력하기 시작하면 자동 찾기는 멈춤
                    if isLocating, club == nil, !newValue.isEmpty { cancelLocate() }
                }

            HStack(spacing: 8) {
                chipButton("근처 골프장 찾기", icon: "location.fill") { locate(silent: false) }
                    .disabled(isLocating)
                    .opacity(isLocating ? 0.5 : 1)
                // 위치 확인 중에도 언제든 직접 고를 수 있음
                chipButton("목록에서 선택", icon: "list.bullet") {
                    cancelLocate()
                    showPicker = true
                }
                Spacer(minLength: 0)
            }

            if let club {
                Button {
                    confirming = CourseConfirmRequest(club: club, front: frontNine, back: backNine, detected: false)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Theme.green)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(club.needsNineChoice
                                 ? "\(club.nines[frontNine].name) → \(club.nines[backNine].name) 코스"
                                 : "\(club.name) 정보 적용됨")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            Text("파·핸디캡·거리를 채웠어요")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                        Spacer()
                        Text("확인·수정")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Theme.green)
                    }
                    .padding(12)
                    .background(Theme.greenSoft.opacity(0.6),
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(PressScaleStyle())
            } else {
                if let message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }
                if !courseName.trimmingCharacters(in: .whitespaces).isEmpty {
                    Toggle(isOn: $saveAsMine) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("이 골프장 저장")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            Text("아래에 입력한 파를 저장해 두고, 다음에 여기 오면 자동으로 채워요")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                    }
                    .tint(Theme.green)
                }
            }
        }
        .virdieCard(padding: 18)
        .sheet(isPresented: $showPicker, onDismiss: {
            // 목록 창이 완전히 닫힌 뒤 확인 창을 띄움
            if let picked = pendingPick {
                pendingPick = nil
                confirming = CourseConfirmRequest(club: picked, front: 0,
                                                  back: min(1, picked.nines.count - 1), detected: false)
            }
        }) {
            CoursePickerSheet { picked in pendingPick = picked }
        }
        .sheet(item: $confirming) { request in
            CourseConfirmSheet(request: request) { front, back in
                // 수정한 파가 반영된 최신 정보로 다시 읽음
                apply(CourseCatalog.shared.club(id: request.club.id) ?? request.club, front: front, back: back)
            }
        }
        .task {
            // 새 라운드 화면을 열면 한 번 자동으로 근처 골프장을 찾아봄
            guard !didAutoLocate, club == nil, courseName.isEmpty else { return }
            didAutoLocate = true
            // 권한을 아직 묻지 않았으면 자동으로 묻지 않음 → "근처 골프장 찾기"를 누를 때 물어봄
            guard !CourseLocator.shared.needsPermission, !CourseLocator.shared.isDenied else { return }
            locate(silent: true)
        }
    }

    private func chipButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.green)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Theme.greenSoft, in: Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }

    private func apply(_ picked: GolfClub, front: Int, back: Int) {
        club = picked
        frontNine = front
        backNine = back
        message = nil
        onLayoutChange()
    }

    /// 근처 골프장 찾기. 8초 안에 못 찾으면 멈추고 안내 (그 뒤에 늦게 온 결과는 무시)
    private func locate(silent: Bool) {
        locateID += 1
        let id = locateID
        isLocating = true
        message = nil
        print("[골프장 찾기] 시작 #\(id)")

        // 시간 초과
        Task {
            try? await Task.sleep(for: .seconds(locateTimeout))
            guard locateID == id, isLocating else { return }
            print("[골프장 찾기] 시간 초과 #\(id)")
            locateID += 1
            isLocating = false
            message = "위치를 확인하지 못했어요. '목록에서 선택'으로 골라 주세요."
        }

        Task {
            let result = await CourseLocator.shared.findNearbyClub()
            print("[골프장 찾기] 결과 #\(id): \(result)")
            // 취소했거나, 시간이 지났거나, 그사이 직접 골랐으면 무시
            guard locateID == id else { return }
            isLocating = false
            switch result {
            case .known(let found):
                // 자동으로 찾은 골프장도 맞는지 먼저 확인
                confirming = CourseConfirmRequest(club: found, front: 0,
                                                  back: min(1, found.nines.count - 1), detected: true)
            case .unknown(let name):
                if courseName.isEmpty { courseName = name }
                message = "\(name) 근처예요. 아직 Virdie에 코스 정보가 없어서 파는 직접 입력해 주세요."
            case .none:
                message = silent ? nil : "근처에서 골프장을 찾지 못했어요. '목록에서 선택'으로 골라 주세요."
            case .denied:
                message = "위치 권한이 꺼져 있어요. 설정 → Virdie → 위치에서 켜거나, 목록에서 골라 주세요."
            }
        }
    }

    private func cancelLocate() {
        print("[골프장 찾기] 취소")
        locateID += 1
        isLocating = false
    }
}


// MARK: - 골프장 정보 확인 창

struct CourseConfirmRequest: Identifiable {
    let id = UUID()
    let club: GolfClub
    let front: Int
    let back: Int
    /// 위치로 자동으로 찾은 경우 true
    let detected: Bool
}

/// 골프장을 고르면 뜨는 확인 창: 골프장·코스·홀별 파를 보여 주고 틀린 파는 바로 고칠 수 있음
struct CourseConfirmSheet: View {
    @Environment(\.dismiss) private var dismiss
    let request: CourseConfirmRequest
    let onConfirm: (_ front: Int, _ back: Int) -> Void

    @State private var front = 0
    @State private var back = 1
    /// 9홀 코스 이름 → 화면에서 고친 파
    @State private var edited: [String: [Int]] = [:]
    @State private var isEditing = false
    @State private var showGreenSetup = false
    /// 그린 설정 화면을 닫으면 개수를 다시 계산하기 위한 값
    @State private var greenRefresh = 0

    private var club: GolfClub { request.club }
    private var catalog: CourseCatalog { .shared }

    init(request: CourseConfirmRequest, onConfirm: @escaping (_ front: Int, _ back: Int) -> Void) {
        self.request = request
        self.onConfirm = onConfirm
        // 처음 그릴 때부터 올바른 코스 번호로 시작 (9홀 골프장은 전반·후반 모두 0)
        let last = max(request.club.nines.count - 1, 0)
        _front = State(initialValue: min(max(request.front, 0), last))
        _back = State(initialValue: min(max(request.back, 0), last))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header

                    if club.needsNineChoice {
                        VStack(alignment: .leading, spacing: 12) {
                            ninePicker(title: "전반", selection: $front, other: back)
                            ninePicker(title: "후반", selection: $back, other: front)
                        }
                        .virdieCard(padding: 18)
                    }

                    parCard

                    greenCard

                    notice
                }
                .padding(20)
            }
            .scrollIndicators(.hidden)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom) { buttons }
            .navigationTitle(request.detected ? "이 골프장이 맞나요?" : "골프장 정보 확인")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("취소") { dismiss() }.tint(Theme.green)
                }
            }
        }
        .presentationDetents([.large])
        .fullScreenCover(isPresented: $showGreenSetup, onDismiss: { greenRefresh += 1 }) {
            GreenSetupView(club: club, front: front, back: back)
        }
    }

    // MARK: 화면 조각

    /// 그린 위치 (그린까지 거리 표시용)
    private var greenCard: some View {
        let _ = greenRefresh
        let keys = Array(Set(GreenMemory.courseKeys(club: club, front: front, back: back, courseName: club.name)))
        let done = GreenPins.count(in: keys)
        return Button { showGreenSetup = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "flag.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.birdie)
                    .frame(width: 40, height: 40)
                    .background(Theme.birdie.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("그린 위치 \(done)/\(keys.count)")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        HelpButton("그린 위치", "지도에서 각 홀의 그린을 한 번씩 눌러 두면, 라운드 중에 '그린까지 남은 거리'가 바로 나와요. 안 찍어도 라운드는 할 수 있고, 플레이 중 '그린 찍기' 버튼으로도 정할 수 있어요.", size: 18)
                        if done == 0 {
                            Text("추천")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Theme.birdie, in: Capsule())
                        }
                    }
                    Text(done == keys.count
                         ? "모든 홀 설정 완료 · 그린까지 거리가 나와요"
                         : "위성 지도에서 그린을 찍어 두면 첫 라운드부터 그린까지 거리가 나와요")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.secondary)
            }
            .virdieCard(padding: 16)
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .strokeBorder(done == 0 ? Theme.birdie.opacity(0.55) : .clear, lineWidth: 1.5))
        }
        .buttonStyle(PressScaleStyle())
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if request.detected {
                Label("지금 위치 근처의 골프장이에요", systemImage: "location.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.green)
            }
            Text(club.name)
                .font(.system(size: 26, weight: .heavy))
                .foregroundStyle(Theme.ink)
            Text([club.region, club.address].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
            Text("\(club.holeCount)홀 · " + club.nines.map(\.name).joined(separator: " · "))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var parCard: some View {
        let last = club.nines.count - 1
        let frontNine = club.nines[min(front, last)], backNine = club.nines[min(back, last)]
        let frontPars = pars(for: frontNine), backPars = pars(for: backNine)
        let total = (frontPars + backPars).reduce(0, +)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("홀별 파")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text("파 \(total)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.green)
            }
            nineGrid(title: "전반", nine: frontNine, startNumber: 1)
            nineGrid(title: "후반", nine: backNine, startNumber: 10)

            if isEditing {
                Label("고칠 홀의 파를 누르면 3 → 4 → 5 → 6 순서로 바뀌어요. 고친 칸은 주황색으로 표시돼요.",
                      systemImage: "hand.tap.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.birdieText)
            }
            if catalog.hasCorrections(club.id) || !edited.isEmpty {
                Button("원래 정보로 되돌리기", role: .destructive) {
                    catalog.resetCorrections(club.id)
                    edited = [:]
                }
                .font(.footnote.weight(.semibold))
            }
        }
        .virdieCard(padding: 18)
        .sensoryFeedback(.selection, trigger: edited)
    }

    private func nineGrid(title: String, nine: CourseNine, startNumber: Int) -> some View {
        let current = pars(for: nine)
        let original = originalPars(for: nine)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("\(title) · \(nine.name)")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                Spacer()
                Text("파 \(current.reduce(0, +))")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.ink)
            }
            HStack(spacing: 4) {
                ForEach(0..<9, id: \.self) { index in
                    let changed = original.indices.contains(index) && current[index] != original[index]
                    Button {
                        guard isEditing else { return }
                        var list = current
                        list[index] = list[index] >= 6 ? 3 : list[index] + 1
                        edited[nine.name] = list
                    } label: {
                        VStack(spacing: 2) {
                            Text("\(startNumber + index)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.secondary)
                            Text("\(current[index])")
                                .font(.system(size: 18, weight: .heavy, design: .rounded))
                                .foregroundStyle(changed ? Theme.birdieText : Theme.ink)
                            Text(nine.holes[index].distance.map { "\($0)" } ?? " ")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(Theme.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(changed ? Theme.birdie.opacity(0.12)
                                    : (isEditing ? Theme.greenSoft : Theme.control.opacity(0.6)),
                                    in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(changed ? Theme.birdie.opacity(0.6) : .clear, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(startNumber + index)번 홀 파 \(current[index])")
                }
            }
        }
    }

    private var notice: some View {
        Label {
            Text(request.club.needsCheck
                 ? "이 골프장은 아직 실제 스코어카드로 확인하지 않았어요. 첫 티샷 전에 받은 스코어카드와 홀별 파를 비교해 주세요. 다르면 '파 수정'으로 고치면 이 기기에 저장돼 다음에도 적용돼요."
                 : "코스 정보는 공개된 스코어카드를 바탕으로 정리했어요. 받은 스코어카드와 다르면 '파 수정'으로 고쳐 주세요. 고친 내용은 이 기기에 저장돼 다음에도 적용돼요.")
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .foregroundStyle(Theme.secondary)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.control.opacity(0.5), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.snappy) { isEditing.toggle() }
            } label: {
                Label(isEditing ? "수정 끝" : "파 수정", systemImage: isEditing ? "checkmark" : "pencil")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.green)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.greenSoft, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())

            Button(action: confirm) {
                Text(request.detected ? "맞아요, 사용" : "이대로 사용")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(Theme.green, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    private func ninePicker(title: String, selection: Binding<Int>, other: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(title) 코스")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.secondary)
            PillSegment(
                options: club.nines.indices.map { PillOption(value: $0, label: club.nines[$0].name) },
                selection: selection.wrappedValue,
                allowsDeselect: false
            ) { newValue in
                guard let newValue else { return }
                if newValue == other {
                    // 전반·후반이 같으면 서로 바꿈
                    if title == "전반" { back = front } else { front = back }
                }
                selection.wrappedValue = newValue
            }
        }
    }

    // MARK: 데이터

    /// 화면에 보이는 파 (화면에서 고친 값 → 이전에 저장한 수정 → 원본 순)
    private func pars(for nine: CourseNine) -> [Int] {
        edited[nine.name] ?? (catalog.club(id: club.id)?.nines.first { $0.name == nine.name } ?? nine).holes.map(\.par)
    }

    private func originalPars(for nine: CourseNine) -> [Int] {
        (catalog.bundledOriginal + catalog.mine).first { $0.id == club.id }?
            .nines.first { $0.name == nine.name }?.holes.map(\.par) ?? nine.holes.map(\.par)
    }

    private func confirm() {
        for (nineName, pars) in edited {
            catalog.saveCorrection(clubID: club.id, nineName: nineName, pars: pars)
        }
        onConfirm(front, back)
        dismiss()
    }
}
