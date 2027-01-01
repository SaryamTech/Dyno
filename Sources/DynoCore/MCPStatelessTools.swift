import CoreServices
import Foundation

/// Stateless local tools shared by Dyno's in-app MCP server and the standalone DynoMCP stdio helper.
/// All operations execute 100% locally on this Mac using Apple frameworks.
public enum MCPStatelessTools {
    public static let statelessNames: Set<String> = [
        "dyno_calculate", "dyno_ocr", "dyno_pdf_tool", "dyno_image_tool", "dyno_search_files"
    ]

    public static func execute(name: String, arguments: [String: JSONValue]) -> JSONValue? {
        switch name {
        case "dyno_calculate":
            return runCalculate(arguments)
        case "dyno_ocr":
            return runOCR(arguments)
        case "dyno_pdf_tool":
            return runPDFTool(arguments)
        case "dyno_image_tool":
            return runImageTool(arguments)
        case "dyno_search_files":
            return runSearchFiles(arguments)
        default:
            return nil
        }
    }

    private static func runCalculate(_ args: [String: JSONValue]) -> JSONValue {
        guard let expr = args["expression"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !expr.isEmpty else {
            return MCPCatalog.toolResult(text: "Missing required argument: expression", isError: true)
        }
        if let micro = MicroTools.evaluate(expr) {
            var payload: [String: JSONValue] = [
                "kind": .string(micro.kind),
                "title": .string(micro.title),
                "value": .string(micro.value)
            ]
            if let secondary = micro.secondaryValue { payload["secondary"] = .string(secondary) }
            return MCPCatalog.toolResult(json: .object(payload))
        }
        let calculator = Calculator(rates: nil)
        if let answer = calculator.answer(expr) {
            return MCPCatalog.toolResult(json: .object([
                "question": .string(answer.question),
                "result": .string(answer.result),
                "copyText": .string(answer.copyText),
                "detail": .string(answer.detail)
            ]))
        }
        return MCPCatalog.toolResult(text: "Could not evaluate “\(expr)”. Try arithmetic, unit conversions (e.g. '12 kg in lb'), or tools like uuid, pass, sha256, b64, url, json, count, epoch.", isError: true)
    }

    private static func runOCR(_ args: [String: JSONValue]) -> JSONValue {
        guard let rawPath = args["path"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !rawPath.isEmpty else {
            return MCPCatalog.toolResult(text: "Missing required argument: path", isError: true)
        }
        let url = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
        do {
            let text = try LocalFileTools.recognizeText(at: url)
            return MCPCatalog.toolResult(json: .object([
                "path": .string(url.path),
                "text": .string(text),
                "characters": .int(text.count)
            ]))
        } catch {
            return MCPCatalog.toolResult(text: error.localizedDescription, isError: true)
        }
    }

    private static func runPDFTool(_ args: [String: JSONValue]) -> JSONValue {
        guard let op = args["operation"]?.stringValue else {
            return MCPCatalog.toolResult(text: "Missing required argument: operation", isError: true)
        }
        let expand: (String) -> URL = { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        let outputURL = args["output"]?.stringValue.map(expand)

        do {
            switch op {
            case "info":
                guard let path = args["path"]?.stringValue else {
                    return MCPCatalog.toolResult(text: "Missing required argument: path", isError: true)
                }
                let info = try LocalFileTools.pdfInfo(at: expand(path))
                return MCPCatalog.toolResult(json: .object([
                    "pageCount": .int(info.pageCount),
                    "bytes": .int(Int(info.bytes)),
                    "title": .string(info.title),
                    "author": .string(info.author),
                    "isEncrypted": .bool(info.isEncrypted)
                ]))

            case "merge":
                let urls = (args["paths"]?.arrayValue ?? []).compactMap { $0.stringValue }.map(expand)
                guard urls.count >= 2 else {
                    return MCPCatalog.toolResult(text: "Provide at least two PDF paths in 'paths'.", isError: true)
                }
                let target = outputURL ?? LocalFileTools.uniqueOutputURL(near: urls[0], suffix: "merged", extension: "pdf")
                let written = try LocalFileTools.mergePDFs(urls, to: target)
                let info = try LocalFileTools.pdfInfo(at: written)
                return MCPCatalog.toolResult(json: .object([
                    "output": .string(written.path),
                    "pageCount": .int(info.pageCount),
                    "bytes": .int(Int(info.bytes))
                ]))

            case "split":
                guard let path = args["path"]?.stringValue else {
                    return MCPCatalog.toolResult(text: "Missing required argument: path", isError: true)
                }
                let fromPage = args["from_page"]?.intValue ?? 1
                let toPage = args["to_page"]?.intValue ?? fromPage
                let written = try LocalFileTools.splitPDF(at: expand(path), fromPage: fromPage, toPage: toPage, destination: outputURL)
                let info = try LocalFileTools.pdfInfo(at: written)
                return MCPCatalog.toolResult(json: .object([
                    "output": .string(written.path),
                    "pageCount": .int(info.pageCount),
                    "bytes": .int(Int(info.bytes))
                ]))

            case "compress":
                guard let path = args["path"]?.stringValue else {
                    return MCPCatalog.toolResult(text: "Missing required argument: path", isError: true)
                }
                let source = expand(path)
                let before = LocalFileTools.fileSize(at: source)
                let quality = args["quality"]?.doubleValue ?? 0.65
                let written = try LocalFileTools.compressPDF(at: source, quality: quality, destination: outputURL)
                let after = LocalFileTools.fileSize(at: written)
                return MCPCatalog.toolResult(json: .object([
                    "output": .string(written.path),
                    "beforeBytes": .int(Int(before)),
                    "afterBytes": .int(Int(after))
                ]))

            case "images_to_pdf":
                let urls = (args["paths"]?.arrayValue ?? []).compactMap { $0.stringValue }.map(expand)
                guard !urls.isEmpty else {
                    return MCPCatalog.toolResult(text: "Provide at least one image path in 'paths'.", isError: true)
                }
                let target = outputURL ?? LocalFileTools.uniqueOutputURL(near: urls[0], suffix: "combined", extension: "pdf")
                let written = try LocalFileTools.imagesToPDF(urls, to: target)
                let info = try LocalFileTools.pdfInfo(at: written)
                return MCPCatalog.toolResult(json: .object([
                    "output": .string(written.path),
                    "pageCount": .int(info.pageCount),
                    "bytes": .int(Int(info.bytes))
                ]))

            case "pdf_to_images":
                guard let path = args["path"]?.stringValue else {
                    return MCPCatalog.toolResult(text: "Missing required argument: path", isError: true)
                }
                let source = expand(path)
                let folder = outputURL ?? source.deletingLastPathComponent().appendingPathComponent("\(source.deletingPathExtension().lastPathComponent)-pages", isDirectory: true)
                let files = try LocalFileTools.pdfToImages(at: source, toFolder: folder)
                return MCPCatalog.toolResult(json: .object([
                    "folder": .string(folder.path),
                    "files": .array(files.map { .string($0.path) })
                ]))

            default:
                return MCPCatalog.toolResult(text: "Unknown PDF operation: \(op)", isError: true)
            }
        } catch {
            return MCPCatalog.toolResult(text: error.localizedDescription, isError: true)
        }
    }

    private static func runImageTool(_ args: [String: JSONValue]) -> JSONValue {
        guard let op = args["operation"]?.stringValue else {
            return MCPCatalog.toolResult(text: "Missing required argument: operation", isError: true)
        }
        let expand: (String) -> URL = { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
        let outputURL = args["output"]?.stringValue.map(expand)

        do {
            if op == "qr_code" {
                guard let text = args["text"]?.stringValue, !text.isEmpty else {
                    return MCPCatalog.toolResult(text: "Missing required argument: text", isError: true)
                }
                guard let png = LocalFileTools.generateQRCodePNG(for: text) else {
                    return MCPCatalog.toolResult(text: "Failed to generate QR code.", isError: true)
                }
                let target = outputURL ?? FileManager.default.temporaryDirectory.appendingPathComponent("dyno-qr-\(UUID().uuidString.prefix(8)).png")
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try png.write(to: target, options: .atomic)
                return MCPCatalog.toolResult(json: .object([
                    "output": .string(target.path),
                    "bytes": .int(png.count)
                ]))
            }

            guard let path = args["path"]?.stringValue else {
                return MCPCatalog.toolResult(text: "Missing required argument: path", isError: true)
            }
            let source = expand(path)

            switch op {
            case "info":
                let info = try LocalFileTools.imageInfo(at: source)
                return MCPCatalog.toolResult(json: .object([
                    "width": .int(info.width),
                    "height": .int(info.height),
                    "format": .string(info.format),
                    "bytes": .int(Int(info.bytes)),
                    "hasMetadata": .bool(info.hasMetadata)
                ]))

            case "compress":
                let before = LocalFileTools.fileSize(at: source)
                let quality = args["quality"]?.doubleValue ?? 0.72
                let written = try LocalFileTools.compressImage(at: source, quality: quality, destination: outputURL)
                let after = LocalFileTools.fileSize(at: written)
                return MCPCatalog.toolResult(json: .object([
                    "output": .string(written.path),
                    "beforeBytes": .int(Int(before)),
                    "afterBytes": .int(Int(after))
                ]))

            case "convert":
                let formatName = (args["format"]?.stringValue ?? "png").lowercased()
                guard let format = LocalFileTools.ImageFormat(rawValue: formatName) else {
                    return MCPCatalog.toolResult(text: "Unsupported format: \(formatName). Use png, jpeg, heic, or tiff.", isError: true)
                }
                let quality = args["quality"]?.doubleValue ?? 0.85
                let written = try LocalFileTools.convertImage(at: source, to: format, quality: quality, destination: outputURL)
                return MCPCatalog.toolResult(json: .object([
                    "output": .string(written.path),
                    "format": .string(format.rawValue),
                    "bytes": .int(Int(LocalFileTools.fileSize(at: written)))
                ]))

            case "resize":
                let maxDim = args["max_dimension"]?.intValue ?? 1920
                let written = try LocalFileTools.resizeImage(at: source, maxDimension: maxDim, destination: outputURL)
                let info = try LocalFileTools.imageInfo(at: written)
                return MCPCatalog.toolResult(json: .object([
                    "output": .string(written.path),
                    "width": .int(info.width),
                    "height": .int(info.height),
                    "bytes": .int(Int(info.bytes))
                ]))

            case "strip_metadata":
                let written = try LocalFileTools.stripMetadata(at: source, destination: outputURL)
                let info = try LocalFileTools.imageInfo(at: written)
                return MCPCatalog.toolResult(json: .object([
                    "output": .string(written.path),
                    "hasMetadata": .bool(info.hasMetadata),
                    "bytes": .int(Int(info.bytes))
                ]))

            default:
                return MCPCatalog.toolResult(text: "Unknown image operation: \(op)", isError: true)
            }
        } catch {
            return MCPCatalog.toolResult(text: error.localizedDescription, isError: true)
        }
    }

    private static func runSearchFiles(_ args: [String: JSONValue]) -> JSONValue {
        guard let rawQuery = args["query"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !rawQuery.isEmpty else {
            return MCPCatalog.toolResult(text: "Missing required argument: query", isError: true)
        }
        let limit = min(50, max(1, args["limit"]?.intValue ?? 15))
        let parsed = SmartFileQuery.parse(rawQuery)
        let escaped: (String) -> String = { word in
            word.map { "\\\"*?'".contains($0) ? "\\\($0)" : String($0) }.joined()
        }

        var clauses = parsed.filterPredicates()
        for word in parsed.nameWords.prefix(6) {
            let safe = escaped(word)
            clauses.append(safe.count > 3 ? "kMDItemFSName == \"*\(safe)*\"cd" : "kMDItemFSName == \"\(safe)*\"cdw")
        }
        if clauses.isEmpty && parsed.folder != nil {
            clauses.append("kMDItemContentTypeTree == 'public.item'")
        }
        guard !clauses.isEmpty else {
            return MCPCatalog.toolResult(json: .object(["query": .string(rawQuery), "results": .array([])]))
        }

        let condition = clauses.joined(separator: " && ")
        let homeScope: Any = kMDQueryScopeHome as CFString
        let scopes: [Any] = parsed.folder.map { [$0.path()] } ?? [homeScope]
        guard let mdQuery = MDQueryCreate(nil, condition as CFString, nil, [kMDItemFSContentChangeDate] as CFArray) else {
            return MCPCatalog.toolResult(text: "Could not build Spotlight query.", isError: true)
        }
        MDQuerySetSearchScope(mdQuery, scopes as CFArray, 0)
        MDQuerySetSortOptionFlagsForAttribute(mdQuery, kMDItemFSContentChangeDate, UInt32(kMDQueryReverseSortOrderFlag.rawValue))
        MDQuerySetMaxCount(mdQuery, 500)
        guard MDQueryExecute(mdQuery, CFOptionFlags(kMDQuerySynchronous.rawValue)) else {
            return MCPCatalog.toolResult(text: "Spotlight search failed.", isError: true)
        }

        let home = NSHomeDirectory()
        var matches: [String] = []
        for index in 0..<MDQueryGetResultCount(mdQuery) {
            guard let ptr = MDQueryGetResultAtIndex(mdQuery, index),
                  let path = MDItemCopyAttribute(Unmanaged<MDItem>.fromOpaque(ptr).takeUnretainedValue(), kMDItemPath) as? String,
                  FileMatches.isOffered(path, home: home) else { continue }
            matches.append(path)
            if matches.count >= limit * 4 { break }
        }
        let ranked = parsed.nameWords.isEmpty ? Array(matches.prefix(limit)) : Array(FileMatches.ranked(matches, for: parsed.nameWords.joined(separator: " ")).prefix(limit))
        return MCPCatalog.toolResult(json: .object([
            "query": .string(rawQuery),
            "count": .int(ranked.count),
            "results": .array(ranked.map { .string($0) })
        ]))
    }
}
