# ToricAlign

App iPhone de auxílio à marcação do eixo de **LIO tórica** em cirurgia de catarata,
usando o iPhone acoplado ao **split beam MicroREC** (câmera traseira, paisagem) no
microscópio cirúrgico e na lâmpada de fenda.

> **Uso investigacional.** Ferramenta de auxílio — não substitui julgamento clínico
> nem biometria. Validar contra método padrão (caneta/Mendez) nos primeiros casos.
> Distribuição comercial exigiria registro como software-dispositivo médico (ANVISA).

## Por que existe (evidência)

- Marcação manual livre erra em média **3,2–4,6°**; apps de smartphone reduzem para
  **1,3–2,6°** (toriCAM/Pallas 2018; iToric/Khatib 2020, ICC 0,88 vs VERION).
- O maior erro está na **transferência intraoperatória**: mesmo com boa referência,
  o erro total dobra conforme o instrumento de transferência (4,0° vs 8,4°, Lipsky 2019).
  O overlay digital no microscópio substitui essa etapa — é o que o VERION faz.
- **Ciclotorção** sentado→deitado: média absoluta ~4°, ≥5° em 40% dos olhos, até ±12°
  (Nature Sci Rep 2020, 107 olhos). Por isso a referência é capturada **sentado**.
- Cada **1° de desalinhamento ≈ 3,3%** de perda do efeito tórico (3° ≈ 10%; 30° = 100%).
- Meta de erro total do sistema: **≤ 3°**.

## Dois iPhones (lâmpada de fenda + microscópio)

Fluxo com aparelhos distintos (ex.: 12 Pro na lâmpada, 14 Pro no MicroREC do
microscópio): capture e marque no primeiro, depois **Transferência entre
iPhones → Preparar envio → AirDrop**. O arquivo `.toricase` leva caso, foto,
marcações e planejamento; no outro iPhone, tocar no arquivo abre o ToricAlign
e importa tudo. Local, sem nuvem. A assinatura de 7 dias conta por aparelho.

## Fluxo clínico

1. **Foto de referência** — lâmpada de fenda, paciente **sentado**, cabeça bem apoiada,
   fixação ao longe, pupila **não dilatada**. O giroscópio/gravidade grava o horizonte
   verdadeiro no momento do disparo e a foto é salva já nivelada (meridiano 0–180°
   objetivo, mesmo com o iPhone levemente girado no suporte).
2. **Marcação** — ajustar o círculo do limbo, marcar 2–6 **vasos perilímbicos/episclerais**
   (a íris dilata na cirurgia — preferir vasos!), conferir eixo alvo e incisão.
3. **Cirurgia** — microscópio, paciente **deitado**. A referência aparece como fantasma
   sobre o vídeo ao vivo; girar/escalar/mover até os vasos coincidirem. Essa rotação
   absorve ciclotorção + giro de montagem. O transferidor límbico, o eixo alvo (verde),
   a incisão (laranja tracejado) e o círculo de rexe (ciano) acompanham o registro.
   **Trava de giro**: mantém o overlay estável se o iPhone/microscópio girar
   (deriva < ~1°/min; o alinhamento visual é sempre a verdade — reajuste manual re-zera).

## Decisões técnicas (da pesquisa)

- Câmera **wide 1x forçada** (`.builtInWideAngleCamera`) — as outras lentes ficam fora
  do eixo óptico do adaptador. Zoom digital inicial 1,5× para recortar o campo circular.
- **Trava AE/AF** (e o porquê): o reflexo vermelho coaxial numa cena escura engana o
  auto-exposição — travar antes de capturar/operar.
- CoreMotion com referência `.xArbitraryZVertical` (sem magnetômetro — centro cirúrgico
  tem metal demais). Com a câmera para baixo, a gravidade não informa rotação em torno
  da vertical; o yaw do giroscópio é estabilizador de curto prazo, com re-zero automático
  a cada ajuste manual.
- Toggles de segurança física: **180°** (inversão óptica do beam splitter) e inversão de
  sinal do horizonte/giro — verificáveis visualmente no aparelho.
- Dados 100% locais (JSON + JPEG em Documents). Sem rede, sem nuvem (LGPD).

## Estado ideal (ISA resumido)

| Critério | Estado |
|---|---|
| Compila e roda (simulador, olho sintético) | ✅ verificado |
| Fluxo completo caso→captura→marcação→cirurgia | ✅ implementado |
| Instalação/execução no iPhone 12 Pro físico | ✅ verificado (2026-08-13) |
| Orientação da câmera acompanha o aparelho | ✅ verificado em hardware |
| Estabilização por giroscópio (twist no eixo da câmera) | ✅ verificado em hardware — overlay fica parado ao girar o iPhone |
| Cruz de meridianos 0–180°/90–270° (captura + cirurgia) | ✅ implementado |
| Horizonte por gravidade na lâmpada de fenda | ⚠️ implementado, **não verificado em hardware** |
| Auto-registro em olho real (vasos de esclera de verdade) | ⚠️ validado só com olho sintético |
| Registro automático dos vasos (correlação angular, ±15°) | ✅ v2, testado com olho sintético |
| Validação clínica vs marcação manual (≥40 olhos) | ⏳ protocolo no rodapé |

## Registro automático (v2)

Fluxo na cirurgia: alinhe o círculo ao limbo (arrastar + pinça), depois toque em
**Auto**. O algoritmo (`VesselRegistration.swift`, sem dependências externas):

1. amostra um anel de 1,08–1,40× o raio do limbo nas duas imagens;
2. converte o padrão de vasos numa assinatura angular de 360 bins
   (resposta "vermelhidão" R − (G+B)/2, normalizada por anel contra iluminação);
3. correlaciona as assinaturas numa janela de **±15°** ao redor da rotação atual
   (a ciclotorção publicada chega a ±12°) com refinamento subgrau;
4. aplica a rotação só se a confiança for média/alta; senão avisa e mantém o manual.

O ajuste manual continua sendo a verdade final — Auto é um assistente, como no
VERION. Testes de unidade (`ToricAlignTests`) exigem recuperar rotações
conhecidas de −12° a +12° com erro ≤ 0,75° no olho sintético, janela deslocada
e falha limpa em imagem sem textura.

## Rodar

```bash
cd toric-align && xcodegen generate
xcodebuild -project ToricAlign.xcodeproj -scheme ToricAlign \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build
```

No iPhone físico: abrir `ToricAlign.xcodeproj` no Xcode, definir seu Team em
Signing & Capabilities e rodar. No simulador, o app mostra um **olho sintético**
com vasos assimétricos e um slider roxo de "ciclotorção simulada" para treinar o registro.

## Validação sugerida (primeiros casos)

Marcar também com método habitual; fotografar o resultado final; medir desvio entre
eixo do app e eixo da LIO implantada; registrar média ± DP. Meta: ≤ 3° e
cilindro residual ≤ 0,50 D em ≥ 80% (benchmarks da literatura acima).
