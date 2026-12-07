// Convite de captura vindo do QR do Araradental: araracaptura://gravar?envio=<endereço de envio>.
// O endereço já tem o token de uso único; o app só confere se ainda vale e depois envia a gravação.
import Foundation

struct Convite: Equatable {
    let envio: URL

    /// Lê o link aberto pelo QR. Devolve nil se não for um convite do Araradental.
    init?(link: URL) {
        guard link.scheme == "araracaptura", link.host == "gravar",
              let texto = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "envio" })?.value,
              let url = URL(string: texto), ["http", "https"].contains(url.scheme ?? ""),
              url.path.contains("/api/public/jaw-capture/") else { return nil }
        envio = url
    }

    /// Resposta do servidor ao conferir o convite.
    struct Situacao: Decodable { let ok: Bool; let iniciais: String?; let expires_at: String? }
    /// Resposta ao enviar: as medidas calculadas no servidor.
    struct Recebido: Decodable { let ok: Bool; let medidas: [String: Double?]? }
    struct ErroServidor: Decodable { let error: String }

    enum Falha: LocalizedError {
        case servidor(String)
        var errorDescription: String? { if case .servidor(let m) = self { return m }; return nil }
    }

    /// Confere se o convite ainda vale e devolve as iniciais do paciente para mostrar na tela.
    func conferir() async throws -> Situacao {
        let (dados, resposta) = try await URLSession.shared.data(from: envio)
        return try Self.decodificar(dados, resposta)
    }

    /// Envia a gravação (JSON) e devolve as medidas que o servidor calculou.
    func enviar(_ gravacao: Gravacao) async throws -> Recebido {
        var pedido = URLRequest(url: envio)
        pedido.httpMethod = "POST"
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        pedido.httpBody = try JSONEncoder().encode(gravacao)
        pedido.timeoutInterval = 60
        let (dados, resposta) = try await URLSession.shared.data(for: pedido)
        return try Self.decodificar(dados, resposta)
    }

    private static func decodificar<T: Decodable>(_ dados: Data, _ resposta: URLResponse) throws -> T {
        if let http = resposta as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let msg = (try? JSONDecoder().decode(ErroServidor.self, from: dados))?.error ?? "O Araradental respondeu \(http.statusCode)"
            throw Falha.servidor(msg)
        }
        return try JSONDecoder().decode(T.self, from: dados)
    }
}
