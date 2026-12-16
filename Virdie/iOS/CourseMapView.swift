//
//  CourseMapView.swift
//  Virdie iOS 앱 타깃 — 홀 지도 (위성)
//
//  - 내 위치, 그린 위치, 이번 홀의 샷 위치와 경로를 위성 지도에 표시
//  - 지도를 누르면 그 지점까지 거리 + 그 지점에서 그린까지 거리 (레이업 계산)
//  - 그린 정보가 없는 홀은 누른 지점을 "그린"으로 지정할 수 있음 → 다음 라운드에도 사용
//

import MapKit
import SwiftData
import SwiftUI

extension GeoPoint {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(lat: coordinate.latitude, lon: coordinate.longitude)
    }
}

struct CourseMapView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let round: Round
    let hole: HoleScore

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var target: GeoPoint?
    private var locator: ShotLocator { .shared }

    var body: some View {
        let here = locator.currentPoint
        let green = hole.greenPoint
        let shots = hole.shots

        NavigationStack {
            MapReader { proxy in
                Map(position: $position) {
                    UserAnnotation()

                    // 샷 경로
                    if shots.count >= 2 {
                        MapPolyline(coordinates: shots.map(\.coordinate))
                            .stroke(.white.opacity(0.9), lineWidth: 3)
                    }
                    ForEach(Array(shots.enumerated()), id: \.offset) { index, shot in
                        Annotation("", coordinate: shot.coordinate) {
                            Text("\(index + 1)")
                                .font(.system(size: 13, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(Theme.green, in: Circle())
                                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        }
                    }

                    // 그린
                    if let green {
                        Annotation("그린", coordinate: green.coordinate) {
                            Image(systemName: "flag.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(Theme.birdie, in: Circle())
                                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        }
                    }

                    // 누른 지점 (내 위치 → 지점 → 그린)
                    if let target {
                        let line = [here, target, green].compactMap { $0 }.map(\.coordinate)
                        if line.count >= 2 {
                            MapPolyline(coordinates: line)
                                .stroke(.yellow, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                        }
                        Annotation("", coordinate: target.coordinate) {
                            Circle()
                                .fill(.yellow)
                                .frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 2))
                        }
                    }
                }
                .mapStyle(.imagery(elevation: .flat))
                .mapControls {
                    MapUserLocationButton()
                    MapCompass()
                }
                .onTapGesture { point in
                    if let coordinate = proxy.convert(point, from: .local) {
                        withAnimation(.snappy) { target = GeoPoint(coordinate) }
                    }
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) { infoPanel(here: here, green: green) }
            .navigationTitle("\(hole.number)번 홀 · 파 \(hole.par)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { dismiss() }.tint(Theme.green)
                }
            }
            .onAppear {
                locator.start()
                position = initialCamera(here: here, green: green, shots: shots)
            }
        }
        .firstTimeTip(.courseMap)
    }

    // MARK: 아래 정보 카드

    private func infoPanel(here: GeoPoint?, green: GeoPoint?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                metric("그린까지", locator.distance(to: green))
                if target == nil, let fb = locator.frontBack(to: green) {
                    metric("앞(추정)", fb.front)
                    metric("뒤(추정)", fb.back)
                }
                if let target {
                    metric("누른 지점", here.map { Int($0.distance(to: target).rounded()) })
                    if let green {
                        metric("지점→그린", Int(target.distance(to: green).rounded()))
                    }
                }
                if let last = hole.lastShotDistance {
                    metric("직전 샷", last)
                }
            }

            if let target {
                HStack(spacing: 8) {
                    Button {
                        setGreen(target)
                    } label: {
                        Label(green == nil ? "이 지점을 그린으로 지정" : "그린 위치를 여기로 수정", systemImage: "flag.fill")
                            .font(.subheadline.weight(.bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.birdie)
                    Button("지우기") { withAnimation { self.target = nil } }
                        .buttonStyle(.bordered)
                        .tint(Theme.secondary)
                }
            } else {
                if green == nil {
                    Text("그린 정보가 아직 없어요. 지도에서 그린 가운데를 누른 뒤 '그린으로 지정'을 눌러 주세요.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                } else {
                    // 숨은 기능 안내: 지도를 누르면 레이업·해저드 거리
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("지도를 눌러 거리 재기")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Theme.ink)
                            Text("벙커·해저드·레이업 지점을 누르면 거기까지, 그리고 거기서 그린까지 거리가 나와요")
                                .font(.footnote)
                                .foregroundStyle(Theme.secondary)
                        }
                    } icon: {
                        Image(systemName: "hand.tap.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.green)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func metric(_ title: String, _ meters: Int?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.secondary)
            Text(meters.map { "\($0)m" } ?? "–")
                .font(.system(size: 22, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.ink)
                .monospacedDigit()
        }
    }

    // MARK: 동작

    /// 그린을 직접 지정: 이번 홀 거리 표시에 바로 쓰고, 다음 라운드 학습 재료로도 저장
    private func setGreen(_ point: GeoPoint) {
        hole.greenLat = point.lat
        hole.greenLon = point.lon
        if hole.puttLat == nil || hole.putts == 0 {
            hole.puttLat = point.lat
            hole.puttLon = point.lon
        }
        hole.updatedAt = .now
        // 다음 라운드에도 바로 쓰이도록 직접 지정한 그린으로 저장
        if let key = hole.courseKey { GreenPins.set(point, for: key) }
        RoundSync.commit(round, in: context)
        withAnimation { target = nil }
    }

    private func initialCamera(here: GeoPoint?, green: GeoPoint?, shots: [GeoPoint]) -> MapCameraPosition {
        let points = ([here, green].compactMap { $0 } + shots).map(\.coordinate)
        guard points.count >= 2 else {
            if let only = points.first {
                return .camera(MapCamera(centerCoordinate: only, distance: 600))
            }
            return .userLocation(fallback: .automatic)
        }
        let rect = points.map { MKMapRect(origin: MKMapPoint($0), size: MKMapSize(width: 1, height: 1)) }
            .reduce(MKMapRect.null) { $0.union($1) }
        let padded = rect.insetBy(dx: -rect.width * 0.35 - 60, dy: -rect.height * 0.35 - 60)
        return .rect(padded)
    }
}
