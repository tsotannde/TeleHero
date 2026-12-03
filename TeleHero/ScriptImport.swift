import Foundation
import PDFKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

@MainActor enum ScriptImport {
    enum Failure: LocalizedError {
        case tooLarge, noText, locked, unsupported
        var errorDescription: String? {
            switch self {
            case .tooLarge: "Choose a document under 15 MB and 500 PDF pages."
            case .noText: "No readable text was found. For a scanned PDF, copy recognized text into a script or use a text-based PDF."
            case .locked: "This PDF is password protected. Unlock a copy before importing it."
            case .unsupported: "Choose a PDF, RTF, or plain-text document."
            }
        }
    }
    static func read(_ url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        guard (values.fileSize ?? 0) <= 15_000_000 else { throw Failure.tooLarge }
        let data = try Data(contentsOf: url)
        guard data.count <= 15_000_000 else { throw Failure.tooLarge }
        let text: String
        switch url.pathExtension.lowercased() {
        case "pdf":
            guard let pdf = PDFDocument(data: data) else { throw Failure.unsupported }
            guard !pdf.isLocked else { throw Failure.locked }
            guard pdf.pageCount <= 500 else { throw Failure.tooLarge }
            text = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n\n")
        case "rtf":
            text = try NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
        default:
            guard let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else { throw Failure.unsupported }
            text = decoded
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.noText }
        guard text.utf8.count <= 2_000_000 else { throw Failure.tooLarge }
        return text
    }
}
