import Foundation
import AppKit
import PDFKit
import CoreText

@main struct ScriptImportChecks {
    @MainActor static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TeleHeroImportChecks-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let expected = "Hello café 👋\nSecond line."
        let plain = folder.appendingPathComponent("plain.txt")
        try expected.write(to: plain, atomically: true, encoding: .utf8)
        let plainText = try ScriptImport.read(plain); assert(plainText == expected)
        let utf16 = folder.appendingPathComponent("utf16.txt")
        try expected.write(to: utf16, atomically: true, encoding: .utf16)
        let utf16Text = try ScriptImport.read(utf16); assert(utf16Text == expected)
        let rtf = folder.appendingPathComponent("styled.rtf")
        let attributed = NSAttributedString(string: expected, attributes: [.font: NSFont.boldSystemFont(ofSize: 18)])
        try attributed.data(from: NSRange(location: 0, length: attributed.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]).write(to: rtf)
        let rtfText = try ScriptImport.read(rtf); assert(rtfText == expected)
        let pdf = folder.appendingPathComponent("script.pdf")
        var box = CGRect(x: 0, y: 0, width: 400, height: 400)
        let context = CGContext(pdf as CFURL, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 20, y: 300)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "My PDF script", attributes: [.font: NSFont.systemFont(ofSize: 20)])), context)
        context.endPDFPage(); context.closePDF()
        let pdfText = try ScriptImport.read(pdf); assert(pdfText.contains("My PDF script"))
        let empty = folder.appendingPathComponent("empty.txt"); try Data(" \n".utf8).write(to: empty)
        do { _ = try ScriptImport.read(empty); fatalError("Empty imported") } catch { }
        let oversized = folder.appendingPathComponent("big.txt"); try Data(repeating: 65, count: 15_000_001).write(to: oversized)
        do { _ = try ScriptImport.read(oversized); fatalError("Oversized imported") } catch { }
        print("PASS: UTF-8 and UTF-16 line preservation, RTF plain-text extraction, PDF extraction, empty and oversized rejection.")
    }
}
