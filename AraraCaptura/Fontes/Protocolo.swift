// Protocolo de gravação: as etapas na ordem em que o paciente faz, com o tempo de cada uma e o texto
// que aparece na tela. Os nomes das etapas são os do formato (o servidor mede cada uma pelo nome).
import Foundation

struct Etapa: Identifiable {
    let id: String          // nome no arquivo: mih, abertura, protrusao, lateral_direita, lateral_esquerda
    let titulo: String
    let instrucao: String
    /// Etapa com tempo fixo: dura isto. Etapa até o limite: é o tempo máximo (passou, segue sozinha).
    let segundos: Double
    /// true: quem opera toca em "Chegou no limite" quando o paciente chega ao fim do movimento
    /// (nas excursões, quando a ponta do canino passa a ponta do antagonista). Pedido da conferência clínica.
    let ateOLimite: Bool
}

enum Protocolo {
    static let etapas: [Etapa] = [
        Etapa(id: "mih", titulo: "Dentes fechados", instrucao: "Feche os dentes como de costume e fique parado.", segundos: 3, ateOLimite: false),
        // "Segure aberto 2 s" estabiliza o pico da abertura (pedido da conferência clínica).
        Etapa(id: "abertura", titulo: "Abrir e fechar", instrucao: "Abra a boca o máximo que puder, segure aberto 2 segundos e feche. Duas vezes.", segundos: 14, ateOLimite: false),
        // Excursões até o limite, com os dentes encostados; o operador toca quando o paciente chegou e voltou.
        Etapa(id: "protrusao", titulo: "Avançar", instrucao: "Com os dentes encostados, leve o queixo para a frente até não dar mais e volte.", segundos: 15, ateOLimite: true),
        // Direita e esquerda do PACIENTE (na tela do iPhone, que é espelho, ele vê o próprio lado).
        Etapa(id: "lateral_direita", titulo: "Para a direita", instrucao: "Com os dentes encostados, leve o queixo para a sua direita até o canino passar a ponta do de cima, e volte.", segundos: 15, ateOLimite: true),
        Etapa(id: "lateral_esquerda", titulo: "Para a esquerda", instrucao: "Com os dentes encostados, leve o queixo para a sua esquerda até o canino passar a ponta do de cima, e volte.", segundos: 15, ateOLimite: true),
    ]
}
