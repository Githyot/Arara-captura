// Ponto de entrada do app "Arara Captura". O app abre pelo QR do Araradental (araracaptura://gravar?...)
// e grava o movimento da mandíbula com a câmera do Face ID.
import SwiftUI

@main
struct AraraCapturaApp: App {
    @State private var convite: Convite?
    // Um rastreador para o app inteiro: a sessão do ARKit é cara de criar.
    @StateObject private var rastreador = Rastreador(arquivoClipe: Bundle.main.url(forResource: "clipe_marcadores", withExtension: "json"))

    var body: some Scene {
        WindowGroup {
            Group {
                if !Rastreador.aparelhoServe {
                    Text("Este iPhone não tem a câmera do Face ID (TrueDepth), que o registro de movimento precisa.")
                        .multilineTextAlignment(.center).padding()
                } else if !rastreador.clipeCarregado {
                    Text("Falta o arquivo do clipe (clipe_marcadores.json) no app.").padding()
                } else {
                    CapturaView(rastreador: rastreador, convite: convite)
                }
            }
            .onOpenURL { link in convite = Convite(link: link) }
        }
    }
}
