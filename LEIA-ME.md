# Arara Captura (app de iPhone)

Grava o movimento da mandíbula com a câmera do Face ID (TrueDepth) e o clipe com marcadores, e envia
a gravação ao Araradental pelo QR da aba **Movimentos** do paciente.

> Estado: código escrito, **ainda não compilado** (não há Mac nesta conversa). Precisa de um Mac com
> Xcode (ou um Mac alugado na nuvem) e de um iPhone com Face ID.

## Como funciona

1. No Araradental: paciente → **Movimentos** → **Gravar com o iPhone** mostra um QR (vale 30 min, uma gravação).
2. A câmera do iPhone lê o QR e abre o app (`araracaptura://gravar?envio=...`).
3. O app mostra três luzes: **Rosto** (Face ID achou a cabeça), **Marcadores** (achou o clipe) e
   **Profundidade** (o plano da placa veio do sensor de profundidade).
4. Gravação guiada: dentes fechados (3 s), abrir e fechar (8 s), avançar (5 s), direita (5 s), esquerda (5 s).
5. O app envia o JSON (`arara-movimento` v1) e mostra as medidas que o Araradental calculou.

A cada quadro:
- **cabeça** = âncora do rosto do ARKit vista da câmera;
- **clipe** = marcadores ArUco (OpenCV, `solvePnP`) + correção da inclinação e da distância pelo plano
  medido pela profundidade do Face ID (o mesmo cálculo testado em `../clipe/teste_rastreio.py`).

## Compilar (no Mac)

1. Instale o Xcode (App Store) e o XcodeGen: `brew install xcodegen`.
2. Nesta pasta: `xcodegen generate` e abra `AraraCaptura.xcodeproj`.
3. Em *Signing & Capabilities*, escolha o seu time (Apple ID; com a conta gratuita o app expira em 7 dias).
4. Ligue o iPhone no cabo, escolha-o como destino e rode (⌘R). Na primeira vez, autorize o desenvolvedor em
   Ajustes → Geral → VPN e Gerenciamento de Dispositivos.
5. Para a equipe: com a conta paga (US$ 99/ano), *Product → Archive* e envie ao TestFlight.

O OpenCV vem pelo Swift Package Manager (`opencv-spm`, licença Apache 2.0, pode ir em app fechado).

## Arquivos

| Arquivo | O que faz |
|---|---|
| `project.yml` | Projeto do XcodeGen (iOS 16+, esquema `araracaptura`, permissões de câmera e rede local) |
| `Fontes/AraraCapturaApp.swift` | Entrada do app, abre pelo QR |
| `Fontes/Convite.swift` | Lê o link do QR, confere o convite e envia a gravação |
| `Fontes/Rastreador.swift` | Sessão do ARKit, junta cabeça + clipe por quadro, grava por etapa |
| `Fontes/DetectorMarcadores.mm` | OpenCV: acha os ArUco, `solvePnP`, plano da placa pela profundidade |
| `Fontes/Gravacao.swift` | Formato do arquivo enviado |
| `Fontes/Protocolo.swift` | Etapas e textos da gravação |
| `Fontes/CapturaView.swift` | Telas |
| `clipe_marcadores.json` | Cantos dos marcadores do clipe de bancada (gerado por `../clipe/gerar_clipe.py`) |

## Teste na bancada (manequim ou articulador, sem QR)

O Face ID acha a cabeça pelo rosto, e o manequim não tem rosto. No **modo bancada** o iPhone fica parado
no tripé e faz o papel da cabeça (a pose da cabeça vira a identidade e a gravação sai com
`referencia_cabeca: "camera_fixa"`). Por isso o tripé não pode mexer durante a gravação.

1. Abra o app sem QR e ligue **Modo bancada**.
2. iPhone no tripé a uns 25 cm, na altura dos incisivos, com os marcadores do clipe com ✓.
3. Toque **Gravar na bancada** e siga as etapas (MIH parada, abrir e segurar, protrusão e lateralidades
   até o limite, tocando "Chegou no limite e voltou").
4. No fim a tela mostra abertura, laterais e protrusão no ponto incisal, calculadas com a mesma conta do
   Araradental (`Medidas.swift` = `jawrecord-core.js`). Compare com a régua no articulador.
5. **Compartilhar a gravação (JSON)** manda o arquivo por AirDrop ou WhatsApp para conferir no computador
   (`registro-movimento/movimento/movimento.py`).

## O que ainda precisa ser validado na bancada

- Precisão real contra régua/paquímetro com o typodont (o ~0,2 mm é de teste sintético).
- Se a tinta preta dos marcadores some no infravermelho do Face ID (furos na profundidade; o código
  descarta furos e usa a borda bege da placa).
- Se a âncora do rosto do ARKit fica estável quando a boca abre (é pele). Se não ficar, a próxima versão
  usa uma placa de marcadores nos óculos de proteção como referência da cabeça.

## Sem Mac e sem conta paga (caminho escolhido pelo HP em 07/12)

1. A build roda no GitHub Actions num repositório **privado** (`.github/workflows/build-ipa.yml`), sem
   assinatura, e gera `AraraCaptura.ipa` (aba Actions → última execução → Artifacts).
2. No PC Windows: instale o iTunes (versão do site da Apple) e o **Sideloadly**; ligue o iPhone no cabo.
3. No Sideloadly: arraste o `.ipa`, entre com o seu Apple ID (o grátis serve) e clique em Start.
4. No iPhone: Ajustes → Geral → VPN e Gerenciamento de Dispositivos → confiar no seu Apple ID; e ative o
   Modo de Desenvolvedor (Ajustes → Privacidade e Segurança) quando pedir.
5. A assinatura grátis vale **7 dias** (até 3 apps assim por Apple ID): depois, repita o passo 3.

O app só usa câmera e ARKit, que funcionam com a assinatura grátis (não precisa de nenhuma permissão paga).
