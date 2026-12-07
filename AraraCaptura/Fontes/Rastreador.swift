// Rastreador: roda a sessão do ARKit com a câmera do Face ID e, a cada quadro, junta
//  - a pose da cabeça (âncora do rosto do ARKit) e
//  - a pose do clipe (marcadores ArUco + profundidade, pelo DetectorMarcadores),
// as duas no referencial da câmera do OpenCV em mm. Durante a gravação, guarda os quadros por etapa.
import ARKit
import Combine
import UIKit
import simd

// O estado publicado só muda na fila principal; a detecção roda na fila "rastreio".
final class Rastreador: NSObject, ObservableObject {
    // ---------- estado mostrado na tela ----------
    @Published var rostoVisivel = false
    @Published var marcadoresVisiveis = 0
    @Published var usandoProfundidade = false
    @Published var etapaAtual: Etapa?
    @Published var progressoEtapa: Double = 0
    @Published private(set) var gravando = false
    @Published private(set) var gravacaoPronta: Gravacao?
    /// Modo bancada: iPhone parado no tripé fazendo o papel da cabeça (manequim/articulador não têm rosto
    /// para o Face ID). A pose da cabeça vira a identidade: tudo é medido em relação ao próprio iPhone.
    @Published var modoBancada = false {
        didSet { trava.lock(); bancadaNaFila = modoBancada; trava.unlock() }
    }
    private let trava = NSLock()
    private var bancadaNaFila = false                 // cópia lida pela fila "rastreio"

    let sessao = ARSession()
    private let fila = DispatchQueue(label: "rastreio", qos: .userInteractive)  // detecção fora da tela
    private let detector: DetectorMarcadores
    private var ocupado = false                       // só lido e escrito na fila "rastreio"
    private var inicio: TimeInterval?
    private var quadros: [Quadro] = []
    private let nomeClipe: String

    /// Se o arquivo do clipe foi lido (sem ele não há como saber onde ficam os marcadores).
    let clipeCarregado: Bool

    /// Lê os cantos dos marcadores do clipe (clipe_marcadores.json, gerado junto com o STL do clipe).
    init(arquivoClipe: URL?) {
        let json = arquivoClipe.flatMap { try? JSONSerialization.jsonObject(with: Data(contentsOf: $0)) as? [String: Any] } ?? [:]
        var cantos: [NSNumber: [NSNumber]] = [:]
        for m in json["marcadores"] as? [[String: Any]] ?? [] {
            guard let id = m["id"] as? Int, let c = m["cantos_mm"] as? [[Double]], c.count == 4 else { continue }
            cantos[NSNumber(value: id)] = c.flatMap { $0 }.map { NSNumber(value: $0) }
        }
        detector = DetectorMarcadores(comCantos: cantos)
        nomeClipe = json["peca"] as? String ?? "clipe"
        clipeCarregado = !cantos.isEmpty
        super.init()
        sessao.delegate = self
        sessao.delegateQueue = fila
    }

    static var aparelhoServe: Bool { ARFaceTrackingConfiguration.isSupported }

    func ligar() {
        let config = ARFaceTrackingConfiguration()
        config.maximumNumberOfTrackedFaces = 1
        // Maior formato de vídeo da câmera frontal: marcador com mais pixels erra menos.
        if let maior = ARFaceTrackingConfiguration.supportedVideoFormats.max(by: { $0.imageResolution.width < $1.imageResolution.width }) {
            config.videoFormat = maior
        }
        sessao.run(config, options: [.resetTracking, .removeExistingAnchors])
    }

    func desligar() { sessao.pause() }

    func comecarGravacao() {
        quadros.removeAll(keepingCapacity: true)
        inicio = nil
        indiceEtapa = 0
        inicioEtapa = nil
        gravacaoPronta = nil
        gravando = true
    }

    func cancelarGravacao() { gravando = false; etapaAtual = nil }

    // ---------- andamento do protocolo ----------
    private var indiceEtapa = 0
    private var inicioEtapa: TimeInterval?

    /// Toque de "Chegou no limite / voltou": passa para a próxima etapa (só nas etapas até o limite).
    func avancarEtapa() {
        guard gravando, Protocolo.etapas[indiceEtapa].ateOLimite else { return }
        proximaEtapa()
    }

    private func proximaEtapa() {
        indiceEtapa += 1
        inicioEtapa = nil
        if indiceEtapa >= Protocolo.etapas.count { terminar() }
    }

    /// Etapa em curso e progresso (0 a 1) no tempo t do quadro; troca de etapa quando o tempo acaba.
    private func etapaEm(_ t: TimeInterval) -> (Etapa, Double)? {
        while indiceEtapa < Protocolo.etapas.count {
            let e = Protocolo.etapas[indiceEtapa]
            if inicioEtapa == nil { inicioEtapa = t }
            let decorrido = t - (inicioEtapa ?? t)
            if decorrido < e.segundos { return (e, decorrido / e.segundos) }
            proximaEtapa()
        }
        return nil
    }

    private func terminar() {
        gravando = false
        etapaAtual = nil
        let modelo = UIDevice.current.model
        gravacaoPronta = Gravacao(criado_em: ISO8601DateFormatter().string(from: Date()),
                                  aparelho: Aparelho(modelo: modelo, ios: UIDevice.current.systemVersion),
                                  referencia_cabeca: modoBancada ? "camera_fixa" : "face_anchor", fps: 60, clipe: nomeClipe, quadros: quadros)
    }
}

// ---------- conversões de referencial ----------

/// O ARKit usa câmera com y para cima e z para trás, em metros; o OpenCV usa y para baixo e z para a
/// frente. Girar 180° em volta de x converte (F = diag(1, -1, -1)), e metros viram mm.
private func paraOpenCV(_ T: simd_float4x4) -> (simd_double3x3, simd_double3) {
    let F = simd_double3x3(diagonal: simd_double3(1, -1, -1))
    let R = simd_double3x3(simd_double3(Double(T.columns.0.x), Double(T.columns.0.y), Double(T.columns.0.z)),
                           simd_double3(Double(T.columns.1.x), Double(T.columns.1.y), Double(T.columns.1.z)),
                           simd_double3(Double(T.columns.2.x), Double(T.columns.2.y), Double(T.columns.2.z)))
    let t = simd_double3(Double(T.columns.3.x), Double(T.columns.3.y), Double(T.columns.3.z)) * 1000
    return (F * R, F * t)
}

extension Rastreador: ARSessionDelegate {
    /// Chamado na fila "rastreio" (delegateQueue) a cada quadro da câmera.
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard !ocupado else { return }   // o quadro anterior ainda está sendo processado: pula este
        ocupado = true
        defer { ocupado = false }
        processar(frame)
    }

    private func processar(_ frame: ARFrame) {
        // Cabeça: âncora do rosto vista da câmera (câmera⁻¹ · rosto, as duas no mundo do ARKit).
        let rosto = frame.anchors.compactMap { $0 as? ARFaceAnchor }.first(where: { $0.isTracked })
        trava.lock(); let bancada = bancadaNaFila; trava.unlock()
        let cabeca: (simd_double3x3, simd_double3)? = bancada
            ? (matrix_identity_double3x3, .zero)
            : rosto.map { paraOpenCV(simd_mul(frame.camera.transform.inverse, $0.transform)) }

        // Profundidade do Face ID, quando este quadro tem (vem a ~15 por segundo), em metros (Float32).
        var mapa: CVPixelBuffer?
        var Kp = frame.camera.intrinsics
        if let dados = frame.capturedDepthData?.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32) {
            let m = dados.depthDataMap
            mapa = m
            // A profundidade do ARKit vem alinhada à imagem colorida: basta reduzir K na mesma proporção.
            let s = Float(CVPixelBufferGetWidth(m)) / Float(frame.camera.imageResolution.width)
            Kp.columns.0 *= s; Kp.columns.1 *= s
            Kp.columns.2.x *= s; Kp.columns.2.y *= s
        }
        let pose = detector.detectarEm(frame.capturedImage, intrinsecos: frame.camera.intrinsics,
                                       profundidade: mapa, intrinsecosProfundidade: Kp)
        let jaw = rosto?.blendShapes[.jawOpen]?.doubleValue
        let tempo = frame.timestamp

        DispatchQueue.main.async {
            self.rostoVisivel = cabeca != nil
            self.marcadoresVisiveis = pose?.marcadores ?? 0
            if mapa != nil { self.usandoProfundidade = pose?.usouProfundidade ?? false }
            guard self.gravando else { return }
            if self.inicio == nil { self.inicio = tempo }
            let t = tempo - (self.inicio ?? tempo)
            guard self.gravando, let (etapa, progresso) = self.etapaEm(t) else { return }
            self.etapaAtual = etapa
            self.progressoEtapa = progresso
            // Quadro com erro de reprojeção alto (borrado, marcador meio coberto) entra sem a pose do clipe.
            let boa = pose.flatMap { $0.erroReprojecaoPx < 2.0 ? $0 : nil }
            self.quadros.append(Quadro(t: t, etapa: etapa.id,
                                       mand: boa.map { PoseJSON(rotacao: $0.rotacao, translacao: $0.translacao) },
                                       cabeca: cabeca.map { PoseJSON(rotacao: $0.0, translacao: $0.1) },
                                       marcadores: pose?.marcadores ?? 0, erro_px: pose?.erroReprojecaoPx,
                                       profundidade: pose?.usouProfundidade ?? false, jawOpen: jaw))
        }
    }
}
