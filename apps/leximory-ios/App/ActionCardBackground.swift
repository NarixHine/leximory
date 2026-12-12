import SwiftUI

extension Color {
    init(actionTone value: UInt32) {
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255,
                  blue: Double(value & 255) / 255)
    }
}

struct ActionCardBackground: View {
    enum Palette {
        case leaf, mint, sky, meadow

        // Match the section surfaces at OKLCH lightness ≈ 97% by day and 23% at night.
        var paper: (light: UInt32, dark: UInt32) {
            switch self {
            case .leaf: (0xEBF9E6, 0x152017)
            case .mint: (0xE4FAF1, 0x12201C)
            case .sky: (0xE4F8FD, 0x121F24)
            case .meadow: (0xF4F7DE, 0x1A1F12)
            }
        }

        var tint: (light: UInt32, dark: UInt32) {
            switch self {
            case .leaf: (0xB7D5AE, 0x475F4B)
            case .mint: (0xA5D8C4, 0x3D6057)
            case .sky: (0xA4D4DF, 0x3F5D69)
            case .meadow: (0xCBD09C, 0x535C40)
            }
        }

        var halo: (light: UInt32, dark: UInt32) {
            switch self {
            case .leaf: (0xF9FBD1, 0x384729)
            case .mint: (0xD9F6FD, 0x234351)
            case .sky: (0xE8E6FF, 0x383954)
            case .meadow: (0xFFE9C9, 0x4D3924)
            }
        }
    }

    let palette: Palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark
        let paper = Color(actionTone: dark ? palette.paper.dark : palette.paper.light)
        if contrast == .increased {
            paper
        } else {
            let tint = Color(actionTone: dark ? palette.tint.dark : palette.tint.light)
            let halo = Color(actionTone: dark ? palette.halo.dark : palette.halo.light)
            let wash = paper.mix(with: tint, by: 0.42)
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0],    [0.62, 0],    [1, 0],
                    [0, 0.38], [0.56, 0.68], [1, 0.48],
                    [0, 1],    [0.36, 1],    [1, 1]
                ],
                colors: [
                    wash,  paper, wash,
                    paper, paper, tint,
                    paper, wash,  halo
                ]
            )
            .overlay {
                EllipticalGradient(colors: [halo, halo.opacity(0)],
                                   center: UnitPoint(x: 0.72, y: 0.18),
                                   endRadiusFraction: 0.52)
            }
        }
    }
}
