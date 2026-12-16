//
//  GreenSetupView.swift
//  Virdie iOS 앱 타깃 — 라운드 전 그린 위치 설정
//
//  위성 지도에서 홀마다 그린 가운데를 한 번씩 눌러 두면,
//  첫 라운드부터 아이폰·워치에 "그린까지 거리"가 나옵니다.
//  - 저장 위치: GreenPins (이 기기, 코스 키별) → 같은 골프장·같은 코스면 계속 사용
//  - 회색 깃발: 지난 라운드 퍼트 위치로 배운 그린 (누르면 직접 지정한 위치로 바뀜)
//  - 다음 홀로 넘어가면 직전 홀 그린 근처에서 지도가 시작됨 (보통 다음 홀 티가 가까이 있음)
//

import MapKit
import SwiftData
import SwiftUI

struct GreenSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    let club: GolfClub
    let front: Int
    let back: Int

    struct Item: Identifiable, Hashable {
        let id: String       // 코스 키
        let number: Int      // 홀 번호
        let par: Int
        let distance: Int?
    }

    @State private var items: [Item] = []
    @State private var index = 0
    @State private var pins: [String: GeoPoint] = [:]
    @State private var learned: [String: GeoPoint] = [:]
    @State private var position: MapCameraPosition = .automatic

    private var current: Item? { items.indices.contains(index) ? items[index] : nil }
    private var doneCount: Int { items.filter { pins[$0.id] != nil }.count }

    var body: some View {
        NavigationStack {
            MapReader { proxy in
                Map(position: $position) {
                    UserAnnotation()
                    ForEach(markers, id: \.item.id) { marker in
                        Annotation("", coordinate: marker.point.coordinate) {
                            flag(marker.item, learnedOnly: marker.learnedOnly)
                        }
                    }
                }
                .mapStyle(.imagery(elevation: .flat))
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                }
                .onTapGesture { screenPoint in
                    guard let coordinate = proxy.convert(screenPoint, from: .local) else { return }
                    setPin(GeoPoint(coordinate))
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { chips }
            .safeAreaInset(edge: .bottom, spacing: 0) { panel }
            .navigationTitle("그린 위치 설정 \(doneCount)/\(items.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HelpButton("그린 위치 설정", "지도에서 그린 가운데를 누르면 그 홀의 핀이 찍혀요. 아래 번호로 홀을 옮길 수 있고, 다시 누르면 위치가 바뀌어요. 찍어 둔 위치는 다음 방문 때도 쓰여요.")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("완료") { dismiss() }
                        .fontWeight(.bold)
                        .tint(Theme.green)
                }
            }
            .sensoryFeedback(.success, trigger: doneCount)
        }
        .onAppear(perform: load)
        .firstTimeTip(.greenSetup)
    }

    // MARK: 화면 조각

    private var markers: [(item: Item, point: GeoPoint, learnedOnly: Bool)] {
        items.compactMap { item in
            if let pin = pins[item.id] { return (item, pin, false) }
            if let guess = learned[item.id] { return (item, guess, true) }
            return nil
        }
    }

    private func flag(_ item: Item, learnedOnly: Bool) -> some View {
        let isCurrent = item.id == current?.id
        return VStack(spacing: 0) {
            Text("\(item.number)")
                .font(.system(size: isCurrent ? 15 : 12, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: isCurrent ? 32 : 24, height: isCurrent ? 32 : 24)
                .background(learnedOnly ? Color.gray : (isCurrent ? Theme.birdie : Theme.green), in: Circle())
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 8))
                .foregroundStyle(.white)
                .offset(y: -2)
        }
        .onTapGesture {
            if let found = items.firstIndex(of: item) { select(found) }
        }
    }

    private var chips: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { offset, item in
                        let done = pins[item.id] != nil
                        let isCurrent = offset == index
                        Button { select(offset) } label: {
                            Text("\(item.number)")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(done ? .white : Theme.ink)
                                .frame(width: 34, height: 34)
                                .background(done ? Theme.green : Theme.control, in: Circle())
                                .overlay(Circle().strokeBorder(isCurrent ? Theme.birdie : .clear, lineWidth: 3))
                        }
                        .buttonStyle(.plain)
                        .id(offset)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .background(.regularMaterial)
            .onChange(of: index) { _, newValue in
                withAnimation { reader.scrollTo(newValue, anchor: .center) }
            }
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let item = current {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(item.number)번 홀")
                        .font(.system(size: 22, weight: .heavy))
                        .foregroundStyle(Theme.ink)
                    Text("파 \(item.par)" + (item.distance.map { " · \($0)m" } ?? ""))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                    if pins[item.id] != nil {
                        Label("저장됨", systemImage: "checkmark.circle.fill")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Theme.green)
                    }
                }
                Text(hint(for: item))
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Button { select(index - 1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .bold))
                            .frame(width: 52, height: 48)
                            .background(Theme.control, in: Capsule())
                    }
                    .buttonStyle(PressScaleStyle())
                    .disabled(index == 0)
                    .opacity(index == 0 ? 0.4 : 1)

                    if pins[item.id] != nil {
                        Button("지우기") { setPin(nil) }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                            .frame(height: 48)
                            .padding(.horizontal, 14)
                            .background(Theme.control, in: Capsule())
                            .buttonStyle(PressScaleStyle())
                    }

                    Button {
                        if index >= items.count - 1 { dismiss() } else { select(index + 1) }
                    } label: {
                        Text(index >= items.count - 1 ? "완료" : "다음 홀")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Theme.green, in: Capsule())
                    }
                    .buttonStyle(PressScaleStyle())
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func hint(for item: Item) -> String {
        if pins[item.id] != nil {
            return "다른 곳을 누르면 그린 위치가 옮겨져요. 그린 가운데에 가깝게 찍을수록 거리가 정확해요."
        }
        if learned[item.id] != nil {
            return "회색 깃발은 지난 라운드에서 배운 위치예요. 위성 지도에서 그린 가운데를 눌러 확정해 주세요."
        }
        return "위성 지도를 움직여 \(item.number)번 홀 그린을 찾고, 그린 가운데를 눌러 주세요. 확대하면 더 정확해요."
    }

    // MARK: 동작

    private func load() {
        let keys = GreenMemory.courseKeys(club: club, front: front, back: back, courseName: club.name)
        let last = club.nines.count - 1
        var holes: [CourseHole] = []
        if last >= 0 {
            holes = club.nines[min(max(front, 0), last)].holes + club.nines[min(max(back, 0), last)].holes
        }
        var seen = Set<String>()
        var list: [Item] = []
        for (offset, key) in keys.enumerated() where seen.insert(key).inserted {
            let hole = holes.indices.contains(offset) ? holes[offset] : nil
            list.append(Item(id: key, number: offset + 1, par: hole?.par ?? 4, distance: hole?.distance))
        }
        items = list
        pins = GreenPins.all()
        learned = GreenMemory.greens(for: Set(keys), excluding: UUID(), in: context)
        // 아직 안 찍은 첫 홀부터
        select(list.firstIndex { pins[$0.id] == nil } ?? 0, animated: false)
    }

    private func select(_ newIndex: Int, animated: Bool = true) {
        guard items.indices.contains(newIndex) else { return }
        index = newIndex
        let camera = cameraFor(newIndex)
        if animated {
            withAnimation(.easeInOut(duration: 0.4)) { position = camera }
        } else {
            position = camera
        }
    }

    /// 이 홀 그린 → 직전 홀 그린 → 골프장 위치 → 내 위치 순으로 지도 시작점
    private func cameraFor(_ i: Int) -> MapCameraPosition {
        let item = items[i]
        if let point = pins[item.id] ?? learned[item.id] {
            return .camera(MapCamera(centerCoordinate: point.coordinate, distance: 450))
        }
        if i > 0, let previous = pins[items[i - 1].id] ?? learned[items[i - 1].id] {
            return .camera(MapCamera(centerCoordinate: previous.coordinate, distance: 1100))
        }
        if let latitude = club.latitude, let longitude = club.longitude {
            return .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                                     distance: 2200))
        }
        return .userLocation(fallback: .automatic)
    }

    private func setPin(_ point: GeoPoint?) {
        guard let item = current else { return }
        pins[item.id] = point
        GreenPins.set(point, for: item.id)
    }
}
