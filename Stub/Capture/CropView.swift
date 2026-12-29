import SwiftUI

/// Drag the corners or turn the picture, when the automatic crop got it wrong.
struct CropView: View {
    let load: () async -> CGImage?
    let done: (Scan) -> Void

    init(load: @escaping () async -> CGImage?, done: @escaping (Scan) -> Void) {
        self.load = load
        self.done = done
    }

    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    @State private var corners = Self.whole
    @State private var failed = false
    @State private var working = false

    private static let whole = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
    private static let names = ["Top left", "Top right", "Bottom right", "Bottom left"]

    var body: some View {
        NavigationStack {
            Group {
                if let image {
                    GeometryReader { g in editor(image, in: g.size) }.padding(24)
                } else if failed {
                    ContentUnavailableView("That receipt can’t be opened", systemImage: "photo", description: Text("It isn’t on this iPhone, and your folder can’t be reached right now."))
                } else { ProgressView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.ground)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 8) {
                    tool("Rotate", "rotate.right") { rotate() }
                    tool("Find edges", "viewfinder") { if let image { Task { await find(image) } } }
                    tool("Whole picture", "arrow.up.left.and.arrow.down.right") { withAnimation(.snappy) { corners = Self.whole } }
                }
                .padding(.vertical, 10).background(Theme.ground)
                .disabled(image == nil || working)
            }
            .navigationTitle("Crop and rotate")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(image == nil || working) }
            }
        }
        .task {
            guard image == nil else { return }
            guard let loaded = await load() else { failed = true; return }
            await find(loaded)
            image = loaded
        }
    }

    private func editor(_ cg: CGImage, in space: CGSize) -> some View {
        let scale = min(space.width / CGFloat(cg.width), space.height / CGFloat(cg.height))
        let size = CGSize(width: CGFloat(cg.width) * scale, height: CGFloat(cg.height) * scale)
        let points = corners.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        let quad = Path { p in p.addLines(points); p.closeSubpath() }
        return ZStack {
            Image(decorative: cg, scale: 1).resizable()
            Path { p in p.addRect(CGRect(origin: .zero, size: size)); p.addPath(quad) }
                .fill(Theme.ground.opacity(0.6), style: FillStyle(eoFill: true))
            quad.stroke(Theme.blue, style: StrokeStyle(lineWidth: 2, lineJoin: .round))
            ForEach(0..<4, id: \.self) { i in
                Circle().fill(Theme.blue).frame(width: 20, height: 20)
                    .overlay { Circle().strokeBorder(.white, lineWidth: 2) }
                    .frame(width: 48, height: 48).contentShape(.rect)
                    .position(points[i])
                    .gesture(DragGesture(coordinateSpace: .named("picture")).onChanged { move(i, to: $0.location, in: size) })
                    .accessibilityLabel("\(Self.names[i]) corner")
            }
        }
        .frame(width: size.width, height: size.height)
        .coordinateSpace(.named("picture"))
        .frame(width: space.width, height: space.height)
    }

    private func tool(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 20))
                Text(title).font(.figure(.footnote, .medium))
            }
            .frame(maxWidth: .infinity, minHeight: 52).contentShape(.rect)
        }
        .buttonStyle(Pressed()).foregroundStyle(Theme.ink)
    }

    private func move(_ i: Int, to p: CGPoint, in size: CGSize) {
        var next = corners
        next[i] = CGPoint(x: min(max(p.x / size.width, 0), 1), y: min(max(p.y / size.height, 0), 1))
        // Refuse a shape that folds over itself or shrinks to nothing.
        let turns = (0..<4).map { k -> CGFloat in
            let a = next[k], b = next[(k + 1) % 4], c = next[(k + 2) % 4]
            return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x)
        }
        if turns.allSatisfy({ $0 > 0.005 }) { corners = next }
    }

    private func rotate() {
        guard let cg = image else { return }
        let size = CGSize(width: cg.height, height: cg.width)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let turned = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            ctx.cgContext.translateBy(x: size.width, y: 0)
            ctx.cgContext.rotate(by: .pi / 2)
            UIImage(cgImage: cg).draw(at: .zero)
        }
        image = turned.cgImage
        // Each corner moves one place round, so the list still starts at the top left.
        let c = corners.map { CGPoint(x: 1 - $0.y, y: $0.x) }
        corners = [c[3], c[0], c[1], c[2]]
    }

    private func find(_ cg: CGImage) async {
        let found = await Task.detached { Scanner.findCorners(cg) }.value
        withAnimation(.snappy) { corners = found ?? Self.whole }
    }

    private func save() async {
        guard let cg = image else { return }
        working = true
        defer { working = false }
        let c = corners
        guard let scan = await Task.detached(operation: { Scanner.scan(cg, corners: c) }).value else { return }
        done(scan)
        dismiss()
    }
}

extension CGImage {
    /// Opens a saved picture right way up.
    static func load(_ url: URL, longest: Int = 3000) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longest,
        ] as CFDictionary)
    }
}
