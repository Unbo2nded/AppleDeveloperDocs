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

cat > Sources/Shop/Slug.swift <<'SWIFT'
/// "Summer Sale: 20% off!" → "summer-sale-20-off"
func makeSlug(_ title: String) -> String {
    title.lowercased()
        .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        .joined(separator: "-")
}
SWIFT
cat > Sources/Shop/Product.swift <<'SWIFT'
struct Product {
    let title: String

    var slug: String { makeSlug(title) }
}
SWIFT
