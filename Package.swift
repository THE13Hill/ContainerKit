// swift-tools-version:5.9
//
//  Package.swift
//  ContainerKit
//
//  SwiftPM only lets a target hold one language, so the Objective-C half of the framework
//  lives in `ContainerKit` and the three Swift files live in `ContainerKitUI`. Both are
//  published through the single `ContainerKit` product, and the framework target guards the
//  Swift classes against dead stripping with `CKContainerKitUILink`.
//

import PackageDescription

let package = Package(
    name: "ContainerKit",
    platforms: [
        .iOS(.v13)
    ],
    products: [
        .library(
            name: "ContainerKit",
            targets: ["ContainerKit", "ContainerKitUI"]
        )
    ],
    targets: [
        .target(
            name: "ContainerKit",
            path: "Sources/ContainerKit",
            resources: [
                .process("Resources")
            ],
            publicHeadersPath: "include"
        ),
        .target(
            name: "ContainerKitUI",
            dependencies: ["ContainerKit"],
            path: "Sources/ContainerKitUI"
        )
    ]
)
