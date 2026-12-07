// Formato da gravação enviada ao Araradental ("arara-movimento", versão 1). É o mesmo formato lido pelo
// servidor (public/js/jawrecord-core.js) e pelo Arara Lab 3D (registro-movimento/movimento/movimento.py).
// Poses no referencial da câmera do OpenCV (x direita, y para baixo, z para a frente), em mm.
import Foundation
import simd

/// Pose rígida em JSON: R com 9 números por linha e t em mm.
struct PoseJSON: Codable {
    let R: [Double]
    let t: [Double]

    init(rotacao: simd_double3x3, translacao: simd_double3) {
        // simd guarda por coluna; o arquivo é por linha.
        R = (0..<3).flatMap { l in (0..<3).map { c in rotacao[c][l] } }
        t = [translacao.x, translacao.y, translacao.z]
    }
}

/// Um quadro: tempo desde o início (s), etapa do protocolo, pose do clipe (mand) e da cabeça.
struct Quadro: Codable {
    let t: Double
    let etapa: String
    let mand: PoseJSON?
    let cabeca: PoseJSON?
    /// Extras para conferir a qualidade depois (não usados nas medidas).
    let marcadores: Int
    let erro_px: Double?
    let profundidade: Bool
    let jawOpen: Double?
}

struct Aparelho: Codable {
    let modelo: String
    let ios: String
}

struct Gravacao: Codable {
    var formato = "arara-movimento"
    var versao = 1
    let criado_em: String
    let aparelho: Aparelho
    /// "face_anchor": a cabeça vem do rastreio do rosto do ARKit (pele da testa e do nariz).
    let referencia_cabeca: String
    let fps: Int
    let clipe: String
    var quadros: [Quadro]
}
