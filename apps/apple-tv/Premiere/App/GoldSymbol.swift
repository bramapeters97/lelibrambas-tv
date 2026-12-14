import SwiftUI
import LeliBrambasCore

enum GoldSymbol: String, CaseIterable, Codable, Identifiable {
    case ribbon = "MyPremierePlus"
    case clapperboard = "Clapperboard", reel = "Film reel", camera = "Cinema camera", ticket = "Ticket"
    case popcorn = "Popcorn", projector = "Projector", plane = "Aeroplane", palm = "Palm tree"
    case cake = "Birthday cake", confetti = "Party popper"
    var id: String { rawValue }

    /// A shared 32-unit engraving grid with a two-unit safe edge.
    var drawing: Path {
        var p = Path()
        func line(_ points: (CGFloat, CGFloat)...) {
            p.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            p.addEllipse(in: CGRect(x: x-r, y: y-r, width: r*2, height: r*2))
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 2) {
            p.addRoundedRect(in: CGRect(x: x, y: y, width: w, height: h),
                             cornerSize: CGSize(width: r, height: r))
        }
        func arc(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat) {
            p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: a, y: b))
        }
        switch self {
        case .ribbon: break // Always display the master artwork.
        case .clapperboard:
            box(4, 12, 24, 16, 2.6)
            line((4,12),(7,5),(29,5),(26,12))
            line((14,5),(11,12)); line((22,5),(19,12))
            line((13,16.5),(19.5,20),(13,23.5),(13,16.5))
        case .reel:
            circle(15,15,12); circle(15,15,1)
            for i in 0..<5 {
                let t = CGFloat(i) * .pi * 0.4
                circle(15 + sin(t)*7,15 - cos(t)*7,2.4)
            }
            line((15,27),(29,27))
        case .camera:
            box(3,14,18,12); circle(8,9,4); circle(17.5,8,5)
            line((21,18),(29,14),(29,26),(21,22)); line((7,18),(11,18))
        case .ticket:
            line((3,8),(29,8),(29,13)); arc(29,19,23,16)
            p.addLine(to: CGPoint(x:29,y:24));p.addLine(to:CGPoint(x:3,y:24))
            p.addLine(to: CGPoint(x:3,y:19)); arc(3,13,9,16); p.closeSubpath()
            line((21,8),(21,11)); line((21,15),(21,17)); line((21,21),(21,24))
            line((9,13),(15,13)); line((9,18),(13,18))
        case .popcorn:
            line((5,12),(27,12),(24,28),(8,28),(5,12))
            line((12,12),(13,28)); line((20,12),(19,28))
            p.move(to:CGPoint(x:6,y:12)); arc(10,7,3,6); arc(18,6,12,0)
            arc(24,8,24,3); arc(26,12,29,8)
        case .projector:
            box(3,10,26,14,3); circle(21,17,4); line((7,15),(12,15)); line((7,19),(11,19))
            line((7,24),(6,27)); line((25,24),(26,27)); line((10,6),(22,6))
        case .plane:
            line((3,15),(3,12),(13,12),(9,4),(13,4),(20,12),(25,12))
            arc(25,18,33,15);p.addLine(to:CGPoint(x:20,y:18))
            p.addLine(to:CGPoint(x:13,y:27));p.addLine(to:CGPoint(x:9,y:27))
            p.addLine(to:CGPoint(x:13,y:18));p.addLine(to:CGPoint(x:3,y:18));p.closeSubpath()
            p = p.applying(CGAffineTransform(translationX:16,y:16).rotated(by:-0.45).translatedBy(x:-16,y:-16))
        case .palm:
            line((5,28),(27,28))
            p.move(to:CGPoint(x:11,y:28));arc(16,12,16,19);arc(16,28,19,22)
            for (x,y,a,b) in [(3,13,7,5),(6,20,7,13),(10,4,16,4),(24,4,17,3),(29,13,26,5),(26,20,24,12)] {
                p.move(to:CGPoint(x:16,y:12));arc(CGFloat(x),CGFloat(y),CGFloat(a),CGFloat(b))
            }
        case .cake:
            box(5,14,22,13); line((3,27),(29,27))
            p.move(to:CGPoint(x:5,y:19));arc(12,19,8,24);arc(20,19,16,24);arc(27,19,24,24)
            for x: CGFloat in [10,16,22] {
                line((x,14),(x,10)); line((x,6),(x+0.5,4))
            }
        case .confetti:
            line((4,28),(10,11),(21,22),(4,28));line((8,17),(15,24));line((6,22),(10,26))
            p.move(to:CGPoint(x:15,y:11));arc(16,4,13,6)
            p.move(to:CGPoint(x:21,y:16));arc(28,15,26,12)
            line((19,12),(23,8));circle(26,5,1.3);circle(27,22,1);circle(8,5,1)
        }
        return p
    }
}

struct GoldMark: View {
    var symbol: GoldSymbol
    var selected = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var shining = false

    var body: some View {
        if symbol == .ribbon {
            Image("RibbonEmblem")
                .resizable().interpolation(.high).scaledToFit()
                .aspectRatio(1, contentMode: .fit)
                .accessibilityLabel(CinemaBrand.name)
        } else {
            engraving
        }
    }

    private var engraving: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 32
            let path = symbol.drawing.applying(CGAffineTransform(scaleX: scale, y: scale))
            let stroke = StrokeStyle(lineWidth: scale * 1.95, lineCap: .round, lineJoin: .round)
            context.stroke(path.offsetBy(dx: 0, dy: scale * 0.28), with: .color(.brown), style: stroke)
            context.stroke(path, with: .linearGradient(Gradient(colors: [
                Color(red: 1, green: 0.92, blue: 0.69), Palette.gold, .init(red: 0.89, green: 0.65, blue: 0.29),
                Palette.gold
            ]), startPoint: .zero, endPoint: CGPoint(x: size.width * 0.35, y: size.height)), style: stroke)
            context.stroke(path.offsetBy(dx: 0, dy: -scale * 0.62), with: .color(.white.opacity(0.52)),
                           style: StrokeStyle(lineWidth: scale * 0.42, lineCap: .round, lineJoin: .round))
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay {
            if selected && !reduced {
                GeometryReader { geo in
                    LinearGradient(colors: [.clear, .white.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.45).rotationEffect(.degrees(18))
                        .offset(x: geo.size.width * (shining ? 1.2 : -0.65))
                }
                .mask {
                    Canvas { context, size in
                        let scale = min(size.width, size.height) / 32
                        context.stroke(symbol.drawing.applying(.init(scaleX: scale, y: scale)), with: .color(.white),
                                       lineWidth: 2 * scale)
                    }
                }
                .onAppear { withAnimation(.easeInOut(duration: 0.56)) { shining = true } }
                .onDisappear { shining = false }
            }
        }
        .accessibilityLabel(Text(LocalizedStringKey(symbol.rawValue)))
    }
}

struct GoldPicker: View {
    @Binding var symbol: GoldSymbol
    var includeBrand = false
    var body: some View {
        if includeBrand {
            Button { symbol = .ribbon } label: {
                HStack(spacing: 12) {
                    GoldMark(symbol: .ribbon).frame(width: 30, height: 34).accessibilityHidden(true)
                    Text(CinemaBrand.name).font(.subheadline.weight(.semibold))
                    Spacer()
                    if symbol == .ribbon { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.gold) }
                }
                .padding(.horizontal, 15).frame(minHeight: 55)
                .background(.white.opacity(symbol == .ribbon ? 0.115 : 0.055), in: .rect(cornerRadius: 14))
                .overlay {
                    if symbol == .ribbon {
                        RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.gold, lineWidth: 1.3)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(symbol == .ribbon ? .isSelected : [])
            .accessibilityIdentifier("symbol-ribbon")
        }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 5), spacing: 8) {
            ForEach(GoldSymbol.allCases.filter { $0 != .ribbon }) { icon in
                let selected = symbol == icon
                Button { symbol = icon } label: {
                    GoldMark(symbol: icon, selected: selected).frame(width: 32, height: 32)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(.white.opacity(selected ? 0.13 : 0.055), in: .rect(cornerRadius: 13))
                        .overlay { if selected { RoundedRectangle(cornerRadius: 13).strokeBorder(Palette.gold, lineWidth: 1.5) } }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("symbol-\(icon.rawValue)")
            }
        }.sensoryFeedback(.selection, trigger: symbol)
    }
}
