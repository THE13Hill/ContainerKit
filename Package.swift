// swift-tools-version:5.9
//
//  Package.swift
//  ContainerKit
//
//  Purpose: SwiftPM manifest - one product over an Objective-C target and a Swift
//  target, plus the resource bundle the asset catalog ships in.
//
//  Copyright (c) 2024 Rain Tan - see LICENSE for the MIT terms.
//  SPDX-License-Identifier: MIT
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
