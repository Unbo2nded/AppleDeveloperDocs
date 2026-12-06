#!/bin/bash
# Seeds the run's empty workspace with a small Swift package that builds for iOS 18 and macOS 15.
set -euo pipefail

mkdir -p Sources/Shop
cat > Package.swift <<'SWIFT'
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Shop",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "Shop", targets: ["Shop"])],
    targets: [.target(name: "Shop")]
)
SWIFT

cat > Sources/Shop/PriceBadge.swift <<'SWIFT'
import SwiftUI

struct PriceBadge: View {
    let price: String

    var body: some View {
        Text(price)
            .font(.headline)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.thinMaterial, in: Capsule())
    }
}
SWIFT
