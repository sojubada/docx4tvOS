// swift-tools-version:5.7
// 문서 코어(Shared/Core)만 리눅스·맥에서 시험하기 위한 꾸러미. 앱은 project.yml(XcodeGen)로 짓는다.
import PackageDescription

let package = Package(
    name: "OfficeCore",
    targets: [
        .systemLibrary(name: "zlib", path: "Tests/zlib"),
        .target(name: "OfficeCore", dependencies: [.target(name: "zlib", condition: .when(platforms: [.linux]))], path: ".", exclude: ["Tests", "README.md"], sources: ["Shared/Core", "App/Core"]),
        .testTarget(name: "CoreTests", dependencies: ["OfficeCore"], path: "Tests/CoreTests"),
    ]
)
