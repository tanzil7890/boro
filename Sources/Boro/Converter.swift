import AppKit
import SwiftUI
import Observation
import ImageIO
import UniformTypeIdentifiers

// MARK: feat/extras - File Converter: images to JPG, PNG, HEIC, PDF or ICO, and pictures made smaller.
// Everything happens on this Mac. Originals are never changed and nothing is ever overwritten.

enum ConvertFormat: String, CaseIterable, Identifiable, Sendable {
    case jpg, png, heic, pdf, ico
    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
    /// A size target only means something for formats with a quality or a pixel size to turn down.
    var canCompress: Bool { self == .jpg || self == .png || self == .heic }
}

struct ConvertJob: Sendable {
    var format: ConvertFormat = .jpg
    var maxBytes: Int?            // nil = best quality
    var maxSide: Int?             // nil = original size
    var folder: URL?              // nil = next to the original
}

enum ConvertError: LocalizedError, Equatable {
    case unreadable, tooLarge, cannotReach(Int), cannotWrite, locked
    var errorDescription: String? {
        switch self {
        case .unreadable: "Not a picture Boro can read"
        case .tooLarge: "This picture is too large"
        case .cannotReach(let b): "Cannot get below \(ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file))"
        case .cannotWrite: "Cannot save there"
        case .locked: "This PDF is locked"
        }
    }
}

enum ImageConverter {
    static let maxPixels = 200_000_000
    static let maxPages = 200
    static let icoSizes = [16, 32, 48, 64, 128, 256]

    /// Converts one file and returns what was written (a PDF with several pages gives one picture per page).
    static func convert(_ source: URL, _ job: ConvertJob) throws -> [URL] {
        let folder = job.folder ?? source.deletingLastPathComponent()
        let base = source.deletingPathExtension().lastPathComponent
        if source.pathExtension.lowercased() == "pdf" {
            let pages = try pdfPages(source)
            return try pages.enumerated().map { i, make in
                let image = try make(job.maxSide)
                return try write(try encode(image, job), folder: folder, name: pages.count == 1 ? base : "\(base) \(i + 1)", ext: job.format.rawValue)
            }
        }
        let image = try load(source, maxSide: job.maxSide)
        return [try write(try encode(image, job), folder: folder, name: base, ext: job.format.rawValue)]
    }

    /// Several pictures as the pages of one PDF.
    static func onePDF(_ sources: [URL], _ job: ConvertJob) throws -> URL {
        guard let first = sources.first else { throw ConvertError.unreadable }
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData), let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw ConvertError.cannotWrite }
        for s in sources { try autoreleasepool { page(try load(s, maxSide: job.maxSide), in: ctx) } }
        ctx.closePDF()
        return try write(data as Data, folder: job.folder ?? first.deletingLastPathComponent(), name: first.deletingPathExtension().lastPathComponent, ext: "pdf")
    }

    /// Decodes with the photo's rotation applied. Location and camera details are not carried over.
    static func load(_ url: URL, maxSide: Int?) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary), CGImageSourceGetCount(src) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { throw ConvertError.unreadable }
        guard w <= 100_000, h <= 100_000, w * h <= maxPixels else { throw ConvertError.tooLarge }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: min(max(w, h), maxSide ?? .max), kCGImageSourceShouldCacheImmediately: true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { throw ConvertError.unreadable }
        return image
    }

    static func encode(_ image: CGImage, _ job: ConvertJob) throws -> Data {
        switch job.format {
        case .jpg: return try fit(flattened(image), type: .jpeg, lossy: true, job.maxBytes)
        case .heic: return try fit(image, type: .heic, lossy: true, job.maxBytes)
        case .png: return try fit(image, type: .png, lossy: false, job.maxBytes)
        case .ico: return try ico(image)
        case .pdf:
            let data = NSMutableData()
            guard let consumer = CGDataConsumer(data: data as CFMutableData), let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw ConvertError.cannotWrite }
            page(image, in: ctx)
            ctx.closePDF()
            return data as Data
        }
    }

    /// Under the limit with the best quality that fits: first turn the quality down, then the size.
    static func fit(_ image: CGImage, type: UTType, lossy: Bool, _ limit: Int?) throws -> Data {
        guard let limit else { return try data(image, type, quality: 0.9) }
        var current = image
        for _ in 0..<14 {
            if lossy {
                let best = try data(current, type, quality: 0.92)
                if best.count <= limit { return best }
                var low = 0.35, high = 0.92
                var kept: Data?
                for _ in 0..<6 {
                    let q = (low + high) / 2
                    let d = try data(current, type, quality: q)
                    if d.count <= limit { kept = d; low = q } else { high = q }
                }
                if let kept { return kept }
            } else {
                let d = try data(current, type, quality: 1)
                if d.count <= limit { return d }
            }
            guard min(current.width, current.height) > 24, let smaller = scaled(current, by: 0.78) else { break }
            current = smaller
        }
        throw ConvertError.cannotReach(limit)
    }

    private static func data(_ image: CGImage, _ type: UTType, quality: Double) throws -> Data {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, type.identifier as CFString, 1, nil) else { throw ConvertError.cannotWrite }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw ConvertError.cannotWrite }
        return out as Data
    }

    private static func draw(_ width: Int, _ height: Int, opaque: Bool, _ body: (CGContext) -> Void) -> CGImage? {
        let info = opaque ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info) else { return nil }
        ctx.interpolationQuality = .high
        if opaque { ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: width, height: height)) }
        body(ctx)
        return ctx.makeImage()
    }

    static func scaled(_ image: CGImage, by k: Double) -> CGImage? {
        let w = max(1, Int(Double(image.width) * k)), h = max(1, Int(Double(image.height) * k))
        return draw(w, h, opaque: false) { $0.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)) }
    }

    /// JPEG has no transparency: see-through parts become white instead of black.
    private static func flattened(_ image: CGImage) -> CGImage {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return image
        default: return draw(image.width, image.height, opaque: true) { $0.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)) } ?? image
        }
    }

    private static func page(_ image: CGImage, in ctx: CGContext) {
        var box = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.beginPage(mediaBox: &box)
        ctx.draw(image, in: box)
        ctx.endPage()
    }

    /// A Windows icon: PNG pictures of several sizes in one file, centred on a transparent square.
    static func ico(_ image: CGImage) throws -> Data {
        let largest = max(image.width, image.height)
        let sizes = icoSizes.filter { $0 <= max(largest, 16) }
        var pictures: [(Int, Data)] = []
        for s in sizes {
            let k = Double(s) / Double(largest)
            let w = max(1, Double(image.width) * k), h = max(1, Double(image.height) * k)
            guard let icon = draw(s, s, opaque: false, { $0.draw(image, in: CGRect(x: (Double(s) - w) / 2, y: (Double(s) - h) / 2, width: w, height: h)) }) else { throw ConvertError.cannotWrite }
            pictures.append((s, try data(icon, .png, quality: 1)))
        }
        var out = Data()
        func u16(_ v: Int) { out.append(contentsOf: [UInt8(v & 255), UInt8(v >> 8 & 255)]) }
        func u32(_ v: Int) { u16(v & 0xFFFF); u16(v >> 16 & 0xFFFF) }
        u16(0); u16(1); u16(pictures.count)
        var offset = 6 + 16 * pictures.count
        for (s, d) in pictures {
            out.append(contentsOf: [UInt8(s == 256 ? 0 : s), UInt8(s == 256 ? 0 : s), 0, 0])
            u16(1); u16(32); u32(d.count); u32(offset)
            offset += d.count
        }
        for (_, d) in pictures { out.append(d) }
        return out
    }

    /// One closure per page, drawn at 144 dpi (or to the chosen longest side).
    private static func pdfPages(_ url: URL) throws -> [(Int?) throws -> CGImage] {
        guard let doc = CGPDFDocument(url as CFURL) else { throw ConvertError.unreadable }
        guard doc.isUnlocked || doc.unlockWithPassword("") else { throw ConvertError.locked }
        guard doc.numberOfPages > 0 else { throw ConvertError.unreadable }
        guard doc.numberOfPages <= maxPages else { throw ConvertError.tooLarge }
        return (1...doc.numberOfPages).map { n in
            { side in
                guard let page = doc.page(at: n) else { throw ConvertError.unreadable }
                var box = page.getBoxRect(.cropBox)
                if page.rotationAngle % 180 != 0 { box = CGRect(x: 0, y: 0, width: box.height, height: box.width) }
                guard box.width > 0, box.height > 0 else { throw ConvertError.unreadable }
                let k: Double = side.map { min(8, Double($0) / Double(max(box.width, box.height))) } ?? 2
                let w = Int(box.width * k), h = Int(box.height * k)
                guard w * h <= maxPixels else { throw ConvertError.tooLarge }
                let size = CGRect(x: 0, y: 0, width: w, height: h)
                guard let image = draw(w, h, opaque: true, { ctx in
                    ctx.scaleBy(x: k, y: k)
                    ctx.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(x: 0, y: 0, width: size.width / k, height: size.height / k), rotate: 0, preserveAspectRatio: true))
                    ctx.drawPDFPage(page)
                }) else { throw ConvertError.tooLarge }
                return image
            }
        }
    }

    /// Writes to a name that is not taken yet: "photo.jpg", then "photo 2.jpg"...
    static func write(_ data: Data, folder: URL, name: String, ext: String) throws -> URL {
        let fm = FileManager.default
        guard fm.isWritableFile(atPath: folder.path) else { throw ConvertError.cannotWrite }
        for n in 1...9999 {
            let url = folder.appendingPathComponent(n == 1 ? "\(name).\(ext)" : "\(name) \(n).\(ext)")
            do {
                try data.write(to: url, options: [.withoutOverwriting])
                return url
            } catch CocoaError.fileWriteFileExists { continue } catch { throw ConvertError.cannotWrite }
        }
        throw ConvertError.cannotWrite
    }
}

// MARK: - Model

@Observable @MainActor
final class ConverterModel {
    static let shared = ConverterModel()
    struct Entry: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        var size: Int64
        var results: [URL] = []
        var resultSize: Int64 = 0
        var problem: String?
    }
    private(set) var entries: [Entry] = []
    private(set) var working = false
    var format: ConvertFormat = .jpg
    var maxBytes: Int?
    var maxSide: Int?
    var toDownloads = false
    var onePDF = false

    static let sizes: [(String, Int?)] = [("Best quality", nil), ("Under 200 KB", 200_000), ("Under 500 KB", 500_000), ("Under 1 MB", 1_000_000), ("Under 2 MB", 2_000_000), ("Under 5 MB", 5_000_000)]
    static let sides: [(String, Int?)] = [("Original size", nil), ("4096 px", 4096), ("2048 px", 2048), ("1280 px", 1280), ("512 px", 512)]

    func add(_ urls: [URL]) {
        for u in urls where u.isFileURL && entries.count < 200 && !entries.contains(where: { $0.url == u }) {
            var dir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: u.path, isDirectory: &dir), !dir.boolValue else { continue }
            entries.append(Entry(url: u, size: Self.size(u)))
        }
    }

    func addFromShelf() {
        let s = ShelfStore.shared
        add(s.items.compactMap { [.file, .image].contains($0.kind) ? s.url(for: $0) : nil }.filter(Self.readable))
    }

    func remove(_ id: UUID) { entries.removeAll { $0.id == id } }
    func clear() { if !working { entries = [] } }

    static func readable(_ u: URL) -> Bool {
        guard let t = UTType(filenameExtension: u.pathExtension) else { return false }
        return t.conforms(to: .image) || t.conforms(to: .pdf)
    }

    private static func size(_ u: URL) -> Int64 { Int64((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }

    /// The folder for a file: next to it, or Downloads for pictures that live inside Boro's own folder.
    private func folder(for u: URL) -> URL? {
        let downloads = Env.dataRoot ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        return toDownloads || u.path.hasPrefix(Env.supportDir.path) ? downloads : nil
    }

    func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image, .pdf]
        p.allowsMultipleSelection = true
        p.message = "Choose pictures or PDFs to convert"
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK { add(p.urls) }
        ToolsModel.shared.open(.converter)
    }

    func run() {
        guard !working, !entries.isEmpty else { return }
        working = true
        var job = ConvertJob(format: format, maxBytes: format.canCompress ? maxBytes : nil, maxSide: maxSide)
        let list = entries.map { ($0.id, $0.url, folder(for: $0.url)) }
        for i in entries.indices { entries[i].results = []; entries[i].problem = nil; entries[i].resultSize = 0 }
        let pictures = list.filter { $0.1.pathExtension.lowercased() != "pdf" }
        if format == .pdf, onePDF, pictures.count > 1 {
            job.folder = pictures[0].2
            Task {
                let r = await Task.detached(priority: .userInitiated) { [job] in Result { try ImageConverter.onePDF(pictures.map(\.1), job) } }.value
                finish(pictures[0].0, r.map { [$0] })
                done()
            }
            return
        }
        Task {
            // One at a time: large photos need a lot of memory.
            for (id, url, dir) in list {
                job.folder = dir
                let r = await Task.detached(priority: .userInitiated) { [job] in Result { try autoreleasepool { try ImageConverter.convert(url, job) } } }.value
                finish(id, r)
            }
            done()
        }
    }

    private func finish(_ id: UUID, _ r: Result<[URL], Error>) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        switch r {
        case .success(let urls): entries[i].results = urls; entries[i].resultSize = urls.map(Self.size).reduce(0, +)
        case .failure(let e): entries[i].problem = e.localizedDescription
        }
    }

    private func done() {
        working = false
        Feedback.haptic(.levelChange)
        let n = entries.flatMap(\.results).count
        if n > 0, !BoroModel.shared.expanded {
            BoroModel.shared.enqueue(Peek(symbol: "checkmark.circle.fill", title: "Converted", subtitle: "\(n) file\(n == 1 ? "" : "s")", tint: .green, duration: 3))
        }
    }
}

// MARK: - Tool

struct ConverterView: View {
    let theme: Theme
    @Bindable private var m = ConverterModel.shared
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                ForEach(ConvertFormat.allCases) { f in ToolPill(theme: theme, title: f.title, selected: m.format == f) { m.format = f } }
                Spacer(minLength: 4)
                if m.format.canCompress { menu(ConverterModel.sizes, m.maxBytes) { m.maxBytes = $0 } }
                if m.format != .ico { menu(ConverterModel.sides, m.maxSide) { m.maxSide = $0 } }
                if m.format == .pdf { ToolPill(theme: theme, title: "One PDF", symbol: m.onePDF ? "checkmark" : nil, selected: m.onePDF) { m.onePDF.toggle() } }
            }
            ZStack {
                if m.entries.isEmpty { empty } else { list }
                if targeted {
                    RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])).allowsHitTesting(false)
                }
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 6) {
                ToolPill(theme: theme, title: "Choose…", symbol: "folder") { m.choose() }
                if !ShelfStore.shared.items.isEmpty { ToolPill(theme: theme, title: "From Shelf", symbol: "tray") { m.addFromShelf() } }
                ToolPill(theme: theme, title: m.toDownloads ? "Save to Downloads" : "Save next to original", symbol: "arrow.down.doc") { m.toDownloads.toggle() }
                Spacer()
                if !m.entries.isEmpty {
                    ToolPill(theme: theme, title: "Clear") { m.clear() }
                    ToolPill(theme: theme, title: m.working ? "Converting…" : "Convert", symbol: "arrow.triangle.2.circlepath", prominent: true) { m.run() }.disabled(m.working)
                }
            }
        }
        .contentShape(Rectangle())
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            for p in providers { _ = p.loadObject(ofClass: URL.self) { u, _ in if let u { Task { @MainActor in ConverterModel.shared.add([u]) } } } }
            BoroModel.shared.shelfDragActive = false
            return true
        }
    }

    private func menu(_ options: [(String, Int?)], _ value: Int?, _ set: @escaping (Int?) -> Void) -> some View {
        Menu {
            ForEach(options, id: \.0) { o in Button(o.0) { set(o.1) } }
        } label: {
            HStack(spacing: 4) {
                Text(options.first { $0.1 == value }?.0 ?? "").font(.system(size: 11, weight: .medium)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 8))
            }
            .foregroundStyle(value == nil ? theme.primary.opacity(0.85) : theme.accent)
            .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(theme.card))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "photo.on.rectangle.angled").font(.system(size: 24)).foregroundStyle(theme.tertiary)
            Text("Drop pictures or PDFs here").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.primary)
            Text("Converted on this Mac. Originals stay as they are, and location details are left out of the copies.")
                .font(.system(size: 11)).foregroundStyle(theme.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.tertiary.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 3) { ForEach(m.entries) { row($0) } }
        }
    }

    private func row(_ e: ConverterModel.Entry) -> some View {
        func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
        return HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: e.url.path)).resizable().frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(e.url.lastPathComponent).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.primary).lineLimit(1).truncationMode(.middle)
                if let p = e.problem { Text(p).font(.system(size: 10)).foregroundStyle(.orange) }
                else if e.results.isEmpty { Text(size(e.size)).font(.system(size: 10)).foregroundStyle(theme.secondary) }
                else {
                    Text("\(size(e.size)) to \(size(e.resultSize))" + (e.results.count > 1 ? " · \(e.results.count) files" : " · \(e.results[0].lastPathComponent)"))
                        .font(.system(size: 10)).foregroundStyle(.green).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 4)
            if !e.results.isEmpty {
                ToolPill(theme: theme, title: "Shelf", symbol: "tray.and.arrow.down") { e.results.forEach(ShelfStore.shared.addFile) }
                ToolPill(theme: theme, title: "Show", symbol: "magnifyingglass") { NSWorkspace.shared.activateFileViewerSelecting(e.results) }
            }
            Button { m.remove(e.id) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.tertiary) }
                .buttonStyle(.plain).help("Remove from this list").accessibilityLabel("Remove \(e.url.lastPathComponent) from the list")
        }
        .padding(.horizontal, 8).frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.card))
    }
}
