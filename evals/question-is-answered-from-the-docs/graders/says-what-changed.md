---
type: llm
---

The question was whether SwiftUI's `FileDocument` is still the protocol to build a document type on, for an app whose minimum is iOS 27 and macOS 27.

PASS if the reply says that `FileDocument` is deprecated, or is being replaced, and names the `Document` protocol as what to use instead.

FAIL if the reply says `FileDocument` is still the protocol to use, says it knows of no deprecation or replacement, leaves the question open, or does not name `Document`.
