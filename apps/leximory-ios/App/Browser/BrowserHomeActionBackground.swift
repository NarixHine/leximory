import SwiftUI

struct BrowserHomeActionBackground: View {
    let paper: Color
    let tint: Color
    let halo: Color
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if contrast == .increased {
            paper
        } else {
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
