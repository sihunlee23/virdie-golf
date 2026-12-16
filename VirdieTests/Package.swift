// swift-tools-version:5.10
// (5.10 → Swift 5 언어 모드: 앱과 같은 방식으로 컴파일)
//
// Virdie 핵심 로직 자동 테스트
//
// 앱 프로젝트(Virdie.xcodeproj)는 건드리지 않고, 앱의 실제 코드 파일을 그대로 가져와(심볼릭 링크) 검사합니다.
//   Sources/VirdieCore/*.swift → ../../../Virdie/Shared/*.swift
//
// 실행:  cd VirdieTests && swift test
//   또는 Xcode에서 VirdieTests/Package.swift 를 열고 ⌘U
//
import PackageDescription

let package = Package(
    name: "VirdieTests",
    platforms: [.macOS(.v14)],
    products: [],
    targets: [
        .target(
            name: "VirdieCore",
            path: "Sources/VirdieCore"
        ),
        .testTarget(
            name: "VirdieCoreTests",
            dependencies: ["VirdieCore"],
            path: "Tests/VirdieCoreTests"
        ),
    ]
)
