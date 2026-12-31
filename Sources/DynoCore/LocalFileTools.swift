import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Native, 100% offline PDF, Image, QR, and OCR operations built exclusively on Apple frameworks.
/// Shared by Dyno's Drop Shelf, Launcher micro-tools, and the Local MCP server.
public enum LocalFileTools {
    public enum ToolError: LocalizedError, Sendable {
        case unreadableFile(String)
        case invalidOperation(String)
        case writeFailed(String)

        public var errorDescription: String? {
            switch self {
            case .unreadableFile(let msg), .invalidOperation(let msg), .writeFailed(let msg): return msg
            }
        }
    }

    public enum ImageFormat: String, CaseIterable, Codable, Sendable {
        case png, jpeg, heic, tiff

        public var utType: UTType {
            switch self {
            case .png: return .png
            case .jpeg: return .jpeg
            case .heic: return .heic
            case .tiff: return .tiff
            }
        }

        public var fileExtension: String {
            switch self {
            case .png: return "png"
            case .jpeg: return "jpg"
            case .heic: return "heic"
            case .tiff: return "tiff"
            }
        }
    }

    public struct ImageInfo: Codable, Equatable, Sendable {
        public var width: Int
        public var height: Int
        public var format: String
        public var bytes: Int64
        public var hasMetadata: Bool
    }

    public struct PDFInfo: Codable, Equatable, Sendable {
        public var pageCount: Int
        public var bytes: Int64
        public var title: String
        public var author: String
        public var isEncrypted: Bool
    }

    public static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "webp", "bmp", "gif"]

    public static func isImage(_ url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    public static func isPDF(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf"
    }

    public static func fileSize(at url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    public static func uniqueOutputURL(near source: URL, suffix: String, extension ext: String? = nil) -> URL {
        let directory = source.deletingLastPathComponent()
        let stem = source.deletingPathExtension().lastPathComponent
        let targetExt = ext ?? source.pathExtension
        var candidate = directory.appendingPathComponent("\(stem)-\(suffix).\(targetExt)")
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(stem)-\(suffix)-\(counter).\(targetExt)")
            counter += 1
        }
        return candidate
    }

    // MARK: - Image Operations

    public static func imageInfo(at url: URL) throws -> ImageInfo {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw ToolError.unreadableFile("Could not read image at \(url.lastPathComponent).")
        }
        let properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        let typeString = (CGImageSourceGetType(source) as String?) ?? url.pathExtension
        let exifDict = (properties[kCGImagePropertyExifDictionary] as? [CFString: Any]) ?? [:]
        let structuralExifKeys: Set<CFString> = [
            kCGImagePropertyExifPixelXDimension,
            kCGImagePropertyExifPixelYDimension,
            kCGImagePropertyExifColorSpace,
            kCGImagePropertyExifVersion
        ]
        let hasIdentifyingExif = exifDict.keys.contains { !structuralExifKeys.contains($0) }
        let gps = (properties[kCGImagePropertyGPSDictionary] as? [CFString: Any])?.isEmpty == false
        let iptc = (properties[kCGImagePropertyIPTCDictionary] as? [CFString: Any])?.isEmpty == false
        let tiff = (properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]) ?? [:]
        let identifyingTIFF = tiff[kCGImagePropertyTIFFMake] != nil
            || tiff[kCGImagePropertyTIFFModel] != nil
            || tiff[kCGImagePropertyTIFFSoftware] != nil
            || tiff[kCGImagePropertyTIFFArtist] != nil
            || tiff[kCGImagePropertyTIFFCopyright] != nil
            || tiff[kCGImagePropertyTIFFDateTime] != nil
        let png = (properties[kCGImagePropertyPNGDictionary] as? [CFString: Any]) ?? [:]
        let identifyingPNG = png[kCGImagePropertyPNGSoftware] != nil
            || png[kCGImagePropertyPNGAuthor] != nil
            || png[kCGImagePropertyPNGDescription] != nil
            || png[kCGImagePropertyPNGComment] != nil
            || png[kCGImagePropertyPNGCopyright] != nil
            || png[kCGImagePropertyPNGTitle] != nil
        let hasMetadata = hasIdentifyingExif || gps || iptc || identifyingTIFF || identifyingPNG
        return ImageInfo(width: width, height: height, format: typeString, bytes: fileSize(at: url), hasMetadata: hasMetadata)
    }

    public static func convertImage(at sourceURL: URL, to format: ImageFormat, quality: Double = 0.82, destination: URL? = nil, stripMetadata: Bool = false) throws -> URL {
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ToolError.unreadableFile("Could not decode image \(sourceURL.lastPathComponent).")
        }
        let outputURL = destination ?? uniqueOutputURL(near: sourceURL, suffix: format.rawValue, extension: format.fileExtension)
        try writeImage(cgImage, to: outputURL, type: format.utType, quality: quality, originalProperties: stripMetadata ? nil : (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]))
        return outputURL
    }

    public static func compressImage(at sourceURL: URL, quality: Double = 0.72, destination: URL? = nil) throws -> URL {
        let clamped = min(0.95, max(0.15, quality))
        let ext = sourceURL.pathExtension.lowercased()
        let targetFormat: ImageFormat = ext == "heic" ? .heic : .jpeg
        let outputURL = destination ?? uniqueOutputURL(near: sourceURL, suffix: "compressed", extension: targetFormat.fileExtension)
        return try convertImage(at: sourceURL, to: targetFormat, quality: clamped, destination: outputURL, stripMetadata: false)
    }

    public static func resizeImage(at sourceURL: URL, maxDimension: Int, destination: URL? = nil) throws -> URL {
        guard maxDimension >= 16, maxDimension <= 16384 else {
            throw ToolError.invalidOperation("Target dimension must be between 16 and 16384 pixels.")
        }
        guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else {
            throw ToolError.unreadableFile("Could not read image \(sourceURL.lastPathComponent).")
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ToolError.invalidOperation("Could not resize \(sourceURL.lastPathComponent).")
        }
        let format = formatForExtension(sourceURL.pathExtension)
        let outputURL = destination ?? uniqueOutputURL(near: sourceURL, suffix: "\(maxDimension)px", extension: format.fileExtension)
        try writeImage(thumbnail, to: outputURL, type: format.utType, quality: 0.85, originalProperties: nil)
        return outputURL
    }

    public static func stripMetadata(at sourceURL: URL, destination: URL? = nil) throws -> URL {
        let format = formatForExtension(sourceURL.pathExtension)
        let outputURL = destination ?? uniqueOutputURL(near: sourceURL, suffix: "clean", extension: format.fileExtension)
        return try convertImage(at: sourceURL, to: format, quality: 0.9, destination: outputURL, stripMetadata: true)
    }

    private static func formatForExtension(_ ext: String) -> ImageFormat {
        switch ext.lowercased() {
        case "jpg", "jpeg": return .jpeg
        case "heic", "heif": return .heic
        case "tiff", "tif": return .tiff
        default: return .png
        }
    }

    private static func writeImage(_ image: CGImage, to url: URL, type: UTType, quality: Double, originalProperties: [CFString: Any]?) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw ToolError.writeFailed("Could not create image destination for \(url.lastPathComponent).")
        }
        var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: min(1.0, max(0.05, quality))]
        if let original = originalProperties {
            if let orientation = original[kCGImagePropertyOrientation] {
                properties[kCGImagePropertyOrientation] = orientation
            }
        }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError.writeFailed("Failed to write \(url.lastPathComponent).")
        }
    }

    // MARK: - PDF Operations

    public static func pdfInfo(at url: URL) throws -> PDFInfo {
        guard let document = PDFDocument(url: url) else {
            throw ToolError.unreadableFile("Could not open PDF \(url.lastPathComponent).")
        }
        let attrs = document.documentAttributes ?? [:]
        return PDFInfo(
            pageCount: document.pageCount,
            bytes: fileSize(at: url),
            title: (attrs[PDFDocumentAttribute.titleAttribute] as? String) ?? "",
            author: (attrs[PDFDocumentAttribute.authorAttribute] as? String) ?? "",
            isEncrypted: document.isEncrypted
        )
    }

    public static func mergePDFs(_ urls: [URL], to destination: URL) throws -> URL {
        guard urls.count >= 2 else {
            throw ToolError.invalidOperation("Select at least two PDF files to merge.")
        }
        let merged = PDFDocument()
        var insertIndex = 0
        for url in urls {
            guard let doc = PDFDocument(url: url) else {
                throw ToolError.unreadableFile("Could not open PDF \(url.lastPathComponent).")
            }
            for pageIndex in 0..<doc.pageCount {
                if let page = doc.page(at: pageIndex) {
                    merged.insert(page, at: insertIndex)
                    insertIndex += 1
                }
            }
        }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard merged.write(to: destination) else {
            throw ToolError.writeFailed("Failed to write merged PDF to \(destination.lastPathComponent).")
        }
        return destination
    }

    /// Extracts an inclusive 1-based page range [fromPage...toPage] into a new PDF.
    public static func splitPDF(at sourceURL: URL, fromPage: Int, toPage: Int, destination: URL? = nil) throws -> URL {
        guard let document = PDFDocument(url: sourceURL) else {
            throw ToolError.unreadableFile("Could not open PDF \(sourceURL.lastPathComponent).")
        }
        guard document.pageCount > 0 else {
            throw ToolError.invalidOperation("This PDF has no pages.")
        }
        let start = max(1, min(document.pageCount, fromPage))
        let end = max(start, min(document.pageCount, toPage))
        let output = PDFDocument()
        for pageNumber in start...end {
            if let page = document.page(at: pageNumber - 1) {
                output.insert(page, at: output.pageCount)
            }
        }
        let target = destination ?? uniqueOutputURL(near: sourceURL, suffix: "p\(start)-\(end)", extension: "pdf")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard output.write(to: target) else {
            throw ToolError.writeFailed("Failed to write split PDF.")
        }
        return target
    }

    /// Re-renders pages as compact JPEG-backed PDF pages for fast local size reduction.
    public static func compressPDF(at sourceURL: URL, quality: Double = 0.65, dpi: CGFloat = 144, destination: URL? = nil) throws -> URL {
        guard let document = PDFDocument(url: sourceURL) else {
            throw ToolError.unreadableFile("Could not open PDF \(sourceURL.lastPathComponent).")
        }
        guard document.pageCount > 0 else {
            throw ToolError.invalidOperation("This PDF has no pages.")
        }
        let target = destination ?? uniqueOutputURL(near: sourceURL, suffix: "compressed", extension: "pdf")
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)

        let scale = max(72, min(300, dpi)) / 72.0
        let firstBounds = document.page(at: 0)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 612, height: 792)
        var mediaBox = firstBounds
        guard let consumer = CGDataConsumer(url: target as CFURL),
              let pdfContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw ToolError.writeFailed("Could not create compressed PDF.")
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            var box = page.bounds(for: .mediaBox)
            let pixelWidth = max(1, Int((box.width * scale).rounded()))
            let pixelHeight = max(1, Int((box.height * scale).rounded()))
            guard let bitmap = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { continue }
            bitmap.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            bitmap.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
            bitmap.scaleBy(x: scale, y: scale)
            bitmap.translateBy(x: -box.origin.x, y: -box.origin.y)
            page.draw(with: .mediaBox, to: bitmap)

            guard let rendered = bitmap.makeImage(),
                  let jpegData = encodeJPEG(rendered, quality: quality),
                  let provider = CGDataProvider(data: jpegData as CFData),
                  let jpegImage = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
                continue
            }
            pdfContext.beginPage(mediaBox: &box)
            pdfContext.draw(jpegImage, in: box)
            pdfContext.endPage()
        }
        pdfContext.closePDF()
        return target
    }

    public static func imagesToPDF(_ imageURLs: [URL], to destination: URL) throws -> URL {
        guard !imageURLs.isEmpty else {
            throw ToolError.invalidOperation("Provide at least one image to build a PDF.")
        }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        var initialBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(url: destination as CFURL),
              let pdfContext = CGContext(consumer: consumer, mediaBox: &initialBox, nil) else {
            throw ToolError.writeFailed("Could not create PDF at \(destination.lastPathComponent).")
        }
        var added = 0
        for url in imageURLs {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
            var box = CGRect(x: 0, y: 0, width: CGFloat(image.width), height: CGFloat(image.height))
            pdfContext.beginPage(mediaBox: &box)
            pdfContext.draw(image, in: box)
            pdfContext.endPage()
            added += 1
        }
        pdfContext.closePDF()
        guard added > 0 else {
            try? FileManager.default.removeItem(at: destination)
            throw ToolError.unreadableFile("None of the input files were readable images.")
        }
        return destination
    }

    public static func pdfToImages(at sourceURL: URL, dpi: CGFloat = 144, toFolder folder: URL) throws -> [URL] {
        guard let document = PDFDocument(url: sourceURL) else {
            throw ToolError.unreadableFile("Could not open PDF \(sourceURL.lastPathComponent).")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let scale = max(72, min(300, dpi)) / 72.0
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        var written: [URL] = []

        for index in 0..<document.pageCount {
            guard let page = document.page(at: index) else { continue }
            let box = page.bounds(for: .mediaBox)
            let width = max(1, Int((box.width * scale).rounded()))
            let height = max(1, Int((box.height * scale).rounded()))
            guard let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { continue }
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -box.origin.x, y: -box.origin.y)
            page.draw(with: .mediaBox, to: ctx)
            guard let cgImage = ctx.makeImage() else { continue }
            let out = folder.appendingPathComponent("\(stem)-page-\(index + 1).png")
            try writeImage(cgImage, to: out, type: .png, quality: 1.0, originalProperties: nil)
            written.append(out)
        }
        return written
    }

    // MARK: - QR Code & OCR

    /// Generates crisp, nearest-neighbor scaled QR code PNG data offline with CoreImage.
    public static func generateQRCodePNG(for text: String, dimension: Int = 512) -> Data? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }

        let context = CIContext(options: nil)
        guard let rawCG = context.createCGImage(output, from: output.extent) else { return nil }

        let size = max(128, min(2048, dimension))
        let margin = max(12, size / 14)
        let drawSize = size - margin * 2
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let canvas = CGContext(
            data: nil,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        canvas.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: size, height: size))
        canvas.interpolationQuality = .none
        canvas.draw(rawCG, in: CGRect(x: margin, y: margin, width: drawSize, height: drawSize))

        guard let finalImage = canvas.makeImage() else { return nil }
        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(mutableData, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, finalImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return mutableData as Data
    }

    /// Extracts text from an image file on this Mac using Apple's Vision framework.
    public static func recognizeText(at url: URL) throws -> String {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw ToolError.unreadableFile("File not found: \(url.path)")
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(url: url).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private static func encodeJPEG(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: min(0.95, max(0.15, quality))]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        return CGImageDestinationFinalize(dest) ? (data as Data) : nil
    }
}
