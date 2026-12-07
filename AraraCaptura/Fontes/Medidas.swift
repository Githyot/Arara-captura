// Medidas no ponto incisal calculadas no próprio iPhone (para o teste de bancada, sem Araradental).
// É o mesmo cálculo do servidor (public/js/jawrecord-core.js do Araradental): ponto incisal do clipe
// levado à cabeça em cada quadro, referência = média na MIH, eixos do paciente pela orientação média do
// clipe na MIH, média móvel de 0,1 s contra o tremor e o maior valor de cada etapa.
import Foundation
import simd

struct MedidasIncisal {
    var abertura: Double?
    var lateralDireita: Double?
    var lateralEsquerda: Double?
    var protrusao: Double?
    var desvioAbertura: Double?
    var quadrosValidos: Int

    init(_ g: Gravacao, janela: Double = 0.1) {
        // Pose JSON (linhas) → rotação simd (colunas) e translação.
        func pose(_ p: PoseJSON) -> (simd_double3x3, simd_double3) {
            let R = simd_double3x3(rows: [simd_double3(p.R[0], p.R[1], p.R[2]), simd_double3(p.R[3], p.R[4], p.R[5]), simd_double3(p.R[6], p.R[7], p.R[8])])
            return (R, simd_double3(p.t[0], p.t[1], p.t[2]))
        }
        let validos = g.quadros.filter { $0.mand != nil && $0.cabeca != nil }
        quadrosValidos = validos.count
        // Origem do clipe (ponto incisal) e eixos do clipe escritos no referencial da cabeça.
        let naCabeca: [(ponto: simd_double3, eixos: simd_double3x3)] = validos.map { q in
            let (Rm, tm) = pose(q.mand!), (Rh, th) = pose(q.cabeca!)
            return (Rh.transpose * (tm - th), Rh.transpose * Rm)
        }
        let mih = zip(validos, naCabeca).filter { $0.0.etapa == "mih" }.map { $0.1 }
        guard !mih.isEmpty else { return }
        let origem = mih.map(\.ponto).reduce(.zero, +) / Double(mih.count)
        var eixos = mih.map(\.eixos).reduce(simd_double3x3(), +)
        for k in 0..<3 { eixos[k] = simd_normalize(eixos[k]) }   // colunas = X, Y, Z do paciente
        let desl = naCabeca.map { eixos.transpose * ($0.ponto - origem) }
        let suave = validos.indices.map { i -> simd_double3 in
            let viz = validos.indices.filter { abs(validos[$0].t - validos[i].t) <= janela / 2 }
            return viz.map { desl[$0] }.reduce(.zero, +) / Double(viz.count)
        }
        func maior(_ etapa: String, _ eixo: Int, _ sinal: Double) -> Double? {
            let v = validos.indices.filter { validos[$0].etapa == etapa }.map { suave[$0][eixo] * sinal }
            return v.max().map { ($0 * 10).rounded() / 10 }
        }
        abertura = maior("abertura", 2, -1)
        lateralDireita = maior("lateral_direita", 0, 1)
        lateralEsquerda = maior("lateral_esquerda", 0, -1)
        protrusao = maior("protrusao", 1, 1)
        let ab = validos.indices.filter { validos[$0].etapa == "abertura" }.map { abs(suave[$0].x) }
        desvioAbertura = ab.max().map { ($0 * 10).rounded() / 10 }
    }
}
