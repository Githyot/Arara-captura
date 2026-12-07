// Telas do app: espera do QR, conferência do convite, gravação guiada e envio.
import ARKit
import SceneKit
import SwiftUI

/// Mostra a imagem da câmera frontal da sessão do ARKit (como espelho, para o paciente se ver).
struct VistaCamera: UIViewRepresentable {
    let sessao: ARSession
    func makeUIView(context: Context) -> ARSCNView {
        let v = ARSCNView()
        v.session = sessao
        v.automaticallyUpdatesLighting = false
        return v
    }
    func updateUIView(_ uiView: ARSCNView, context: Context) {}
}

struct CapturaView: View {
    @ObservedObject var rastreador: Rastreador
    let convite: Convite?
    @State private var iniciais: String?
    @State private var mensagem: String?
    @State private var enviando = false
    @State private var medidas: [String: Double?]?
    @State private var arquivoBancada: URL?          // JSON da gravação de bancada, para compartilhar

    var body: some View {
        ZStack(alignment: .bottom) {
            VistaCamera(sessao: rastreador.sessao).ignoresSafeArea()
            VStack(spacing: 12) {
                indicadores
                if let etapa = rastreador.etapaAtual {
                    Text(etapa.titulo).font(.title.bold())
                    Text(etapa.instrucao).multilineTextAlignment(.center)
                    ProgressView(value: rastreador.progressoEtapa)
                    if etapa.ateOLimite {
                        // Quem opera toca quando o paciente chegou ao limite e voltou.
                        Button("Chegou no limite e voltou") { rastreador.avancarEtapa() }.buttonStyle(.borderedProminent)
                    }
                } else if let m = medidas {
                    resultado(m)
                } else {
                    controles
                }
                if let mensagem { Text(mensagem).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            }
            .padding()
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding()
        }
        .onAppear { rastreador.ligar(); Task { await conferirConvite() } }
        .onDisappear { rastreador.desligar() }
        .onChange(of: rastreador.gravacaoPronta != nil) { pronta in
            guard pronta else { return }
            if convite == nil { medirNaBancada() } else { Task { await enviar() } }
        }
        .onChange(of: convite) { _ in medidas = nil; Task { await conferirConvite() } }   // QR de outro paciente
    }

    /// Três luzes: rosto (cabeça), marcadores do clipe e profundidade do Face ID.
    private var indicadores: some View {
        HStack(spacing: 16) {
            // Na bancada não há rosto: o próprio iPhone é a referência, então a luz some.
            if !rastreador.modoBancada {
                Label("Rosto", systemImage: rastreador.rostoVisivel ? "checkmark.circle.fill" : "xmark.circle")
            }
            Label("Marcadores \(rastreador.marcadoresVisiveis)", systemImage: rastreador.marcadoresVisiveis > 0 ? "checkmark.circle.fill" : "xmark.circle")
            Label("Profundidade", systemImage: rastreador.usandoProfundidade ? "checkmark.circle.fill" : "circle.dashed")
        }
        .font(.footnote)
    }

    /// Sem QR: modo bancada (teste no manequim/articulador, medidas na tela). Com QR: gravação do paciente.
    private var controles: some View {
        VStack(spacing: 8) {
            if convite == nil {
                Text("Paciente: abra o QR no Araradental (Movimentos → Gravar com o iPhone).")
                    .font(.footnote).multilineTextAlignment(.center)
                Toggle("Modo bancada (iPhone fixo no tripé, sem rosto)", isOn: $rastreador.modoBancada)
                if rastreador.modoBancada {
                    Button("Gravar na bancada") { arquivoBancada = nil; rastreador.comecarGravacao() }
                        .buttonStyle(.borderedProminent)
                        .disabled(rastreador.marcadoresVisiveis == 0)
                    if let arquivoBancada {
                        ShareLink("Compartilhar a gravação (JSON)", item: arquivoBancada)
                    }
                }
            } else {
                Text("Paciente \(iniciais ?? "…")").font(.headline)
                Text("Celular a uns 25 cm do rosto, na altura da boca. Rosto e marcadores com ✓ antes de começar.")
                    .font(.footnote).multilineTextAlignment(.center)
                Button(enviando ? "Enviando…" : "Começar a gravação") { rastreador.comecarGravacao() }
                    .buttonStyle(.borderedProminent)
                    .disabled(enviando || !rastreador.rostoVisivel || rastreador.marcadoresVisiveis == 0)
            }
        }
    }

    /// Bancada: mede no próprio iPhone e guarda o JSON para mandar por AirDrop/WhatsApp e comparar com a régua.
    private func medirNaBancada() {
        guard let g = rastreador.gravacaoPronta else { return }
        let m = MedidasIncisal(g)
        mensagem = "Bancada: abertura \(fmt(m.abertura)) · direita \(fmt(m.lateralDireita)) · esquerda \(fmt(m.lateralEsquerda)) · protrusão \(fmt(m.protrusao)) · \(m.quadrosValidos) de \(g.quadros.count) quadros com marcador. Compare com a régua."
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bancada-\(Int(Date().timeIntervalSince1970)).json")
        if let dados = try? JSONEncoder().encode(g), (try? dados.write(to: url)) != nil { arquivoBancada = url }
    }

    private func fmt(_ v: Double?) -> String { v.map { String(format: "%.1f mm", $0) } ?? "—" }

    private func resultado(_ m: [String: Double?]) -> some View {
        let mm = { (k: String) in (m[k] ?? nil).map { String(format: "%.1f mm", $0) } ?? "—" }
        return VStack(spacing: 6) {
            Text("Gravação enviada ao Araradental").font(.headline)
            Text("Abertura \(mm("abertura")) · Direita \(mm("lateral_direita")) · Esquerda \(mm("lateral_esquerda")) · Protrusão \(mm("protrusao"))")
                .font(.footnote).multilineTextAlignment(.center)
            Text("Serve para amplitude de movimento. Não programa articulador: a precisão está em validação.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    private func conferirConvite() async {
        guard let convite else { return }
        do { iniciais = try await convite.conferir().iniciais; mensagem = nil }
        catch { mensagem = error.localizedDescription }
    }

    private func enviar() async {
        guard let convite, let gravacao = rastreador.gravacaoPronta else { return }
        enviando = true; defer { enviando = false }
        let validos = gravacao.quadros.filter { $0.mand != nil && $0.cabeca != nil }.count
        guard validos > gravacao.quadros.count / 2 else {
            mensagem = "Menos da metade dos quadros teve rosto e marcadores. Melhore a luz e grave de novo."
            return
        }
        do { medidas = try await convite.enviar(gravacao).medidas; mensagem = nil }
        catch { mensagem = "Não consegui enviar: \(error.localizedDescription). Confira o Wi-Fi e toque em Começar de novo." }
    }
}
