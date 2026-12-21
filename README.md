# ToricAlign

**English summary.** ToricAlign is an open-source iPhone app that helps align toric intraocular lenses (IOLs) during cataract surgery. A gravity-leveled reference photo is taken at the slit lamp with the patient seated; at the surgical microscope, through a beam-splitter adapter (MicroREC), the app overlays the reference, a limbal protractor and the target axis on live video, and registers scleral vessels to correct for cyclotorsion. It makes no network calls, keeps all data on the device, and includes a per-case validation log with CSV export. Status: early (v0.3), 40 unit tests, tested on synthetic eyes and on-device; not yet validated on real eyes.

**Investigational use only.** This is an aid, not a medical device: it does not replace clinical judgment or biometry, has no regulatory clearance (ANVISA, FDA, CE), and must be checked against standard manual marking. Provided as is, without warranty.

Licensed under [Apache-2.0](LICENSE). The documentation below is in Portuguese; issues and pull requests in English are welcome.

App iPhone de auxílio à marcação do eixo de **LIO tórica** em cirurgia de catarata,
usando o iPhone acoplado ao **split beam MicroREC** (câmera traseira, paisagem) no
microscópio cirúrgico e na lâmpada de fenda.

> **Uso investigacional.** Ferramenta de auxílio — não substitui julgamento clínico
> nem biometria. Validar contra método padrão (caneta/Mendez) nos primeiros casos.
> Distribuição comercial exigiria registro como software-dispositivo médico (ANVISA).

Estado: **v0.3.12** (`MARKETING_VERSION`), instalada no iPhone 12 Pro em 2026-12-03. A
0.3.11 foi uma build só de aparelho, sem commit próprio; o commit anterior é a v0.3.10
(`a8cf26b`). iOS 17+, só iPhone, só paisagem, 40 testes de unidade.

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

O app roda em aparelhos distintos: aqui, **iPhone 12 Pro na lâmpada de fenda** e
**iPhone 14 Pro no MicroREC do microscópio**. Capture, marque e planeje no primeiro;
no caso, use **Transferência entre iPhones**, que tem dois caminhos:

- **Salvar no iCloud Drive** — grava o `.toricase` na pasta que você escolher; no outro
  iPhone (mesmo Apple ID), toque em **Importar** na tela inicial ou abra o arquivo pelo
  app Arquivos. Caminho verificado em campo, consultório → centro cirúrgico.
- **Preparar envio direto → Enviar** — AirDrop, WhatsApp ou qualquer destino da folha de
  compartilhamento; no outro iPhone, tocar no arquivo abre o ToricAlign e importa.

Quando o arquivo chega por "abrir em" (AirDrop, Arquivos), o iOS deixa uma cópia em
`Documents/Inbox`; desde a 0.3.10 ela é apagada depois da importação. O arquivo original
escolhido em **Importar** fica onde está.

O `.toricase` é um JSON com o caso, as marcações, o planejamento e a foto de referência
embutida em JPEG. Reimportar o mesmo caso substitui a versão anterior (mesmo id).
A assinatura gratuita da Apple vale 7 dias e conta por aparelho — os dois precisam ser
reinstalados nesse intervalo.

## Fluxo clínico

O caso nasce com o mínimo: **nome (ou iniciais) e olho (OD/OE)**. Nenhum eixo é pedido
antes da biometria. Dentro do caso, cinco passos:

1. **Foto de referência** — lâmpada de fenda, paciente **sentado**, cabeça bem apoiada,
   fixação ao longe, pupila **não dilatada**. A gravidade grava o horizonte verdadeiro no
   momento do disparo e a foto é salva já nivelada (meridiano 0–180° objetivo, mesmo com
   o iPhone levemente girado no suporte). **Trava de ±30°**: acima disso a leitura é
   considerada ruim e a foto é salva sem girar, em vez de sair torta. Se o iPhone estiver
   deitado demais para a gravidade informar o horizonte, aparece um aviso vermelho na tela.
   No mesmo painel: zoom (inicia em 1,5×), trava AE/AF, giro de 180° (para ótica que
   entrega a imagem de cabeça para baixo; a escolha fica lembrada), inversão do sinal
   do horizonte e **Rastrear**. Sobre o vídeo fica um **anel de graus** (número de 10 em
   10°, escala 0–180° nos dois lados), já girado pelo nivelamento para mostrar o meridiano
   que será salvo. Com **Rastrear** ligado (padrão), o app procura o limbo no vídeo e o
   anel acompanha o olho: amarelo em movimento, verde parado. Enquanto não acha o olho, ou
   com o rastreio desligado, fica um guia branco fixo no centro. Se a câmera parar de
   entregar imagem, o anel solta em vez de ficar verde sobre um quadro congelado. No
   disparo o limbo é
   procurado de novo na foto já nivelada e o círculo da marcação nasce sobre ele.
   Depois do disparo o app vai direto para a marcação.
2. **Marcação** — ajustar o círculo do limbo (arrastar = centro, slider = raio, **pinça =
   zoom da visualização**, que não altera a foto salva) e marcar até 6 **vasos
   perilímbicos/episclerais** (a íris dilata na cirurgia — preferir vasos!). Tocar de novo
   sobre um marco o remove. O eixo alvo só aparece aqui se já tiver vindo do planejamento.
   O transferidor traz os graus de 10 em 10°, para conferir o alinhamento da foto.
   **Detectar limbo** procura o limbo na foto e reposiciona o círculo; um aviso verde pede
   a conferência e some quando o círculo é mexido à mão (se não achar, avisa em laranja e
   o círculo fica onde estava). Toque em botão não cria marco, e um toque na foto é
   arrasto **ou** marco, nunca os dois.
3. **Planejamento e relatório** — com a **biometria** em mãos: eixo alvo (0–180°, passo
   0,5°), incisão principal (0–359°), LIO e observações, tudo sobre a referência já
   marcada. **Gerar relatório** produz uma imagem pré-operatória — paciente, olho, eixos,
   LIO e a foto anotada (limbo, transferidor, marcos, eixo verde, incisão laranja) — para
   compartilhar ou arquivar.
4. **Cirurgia** — microscópio, paciente **deitado**. A referência aparece como fantasma
   sobre o vídeo ao vivo (opacidade ajustável); girar/escalar/mover até os vasos
   coincidirem. Essa rotação absorve ciclotorção + giro de montagem. O transferidor
   límbico, o eixo alvo (verde), a incisão (laranja tracejado) e o círculo de rexe (ciano)
   acompanham o registro, com ajuste fino de ±0,1° e ±1°. Sem planejamento salvo, o topo
   avisa **SEM EIXO — defina no Planejamento**.
   **Estabilizar**: usa o giroscópio para manter o overlay parado se o iPhone/microscópio
   girar; o alinhamento visual é sempre a verdade, e qualquer ajuste manual re-zera a
   referência do giro.
   **Gravar** guarda no caso o que o app fez: a rotação aplicada, se o **Auto** (registro
   dos vasos) foi aceito e com que confiança, e se o giroscópio estava ligado. O passo 4
   passa a marcar concluído e essas covariáveis saem no CSV da validação junto com o pós-op.
5. **Resultado pós-operatório** — lâmpada de fenda, pupila **dilatada**, marcas da LIO
   visíveis: o **eixo final da LIO** (0–180°, passo 0,5°, com botões finos), a **marca
   manual** (caneta/Mendez) se a cirurgia também foi marcada assim, o **cilindro residual**
   da refração (passo 0,25 D), data e observações. O painel ao lado mostra ao vivo o
   **desvio app → LIO** — a menor rotação entre o eixo alvo e o final, no círculo de 180°
   (175° → 3° é 8°, não 172°) — verde até 3°, com a perda estimada do efeito tórico
   (≈ 3,3 %/°). O passo só abre depois que o eixo alvo existe no planejamento. É o registro
   de validação: a tela inicial soma os casos com resultado (média ± DP do desvio, fração
   ≤ 3°, fração com cilindro ≤ 0,50 D) e exporta tudo em CSV.

Na tela inicial há ainda o **Modo livre**: transferidor e eixo alvo por slider, sem foto
de referência — um anel de Mendez digital para conferência rápida.

## Decisões técnicas (da pesquisa)

- Câmera **wide 1x forçada** (`.builtInWideAngleCamera`) — as outras lentes ficam fora
  do eixo óptico do adaptador. Zoom digital inicial 1,5× para recortar o campo circular.
- **Trava AE/AF** (e o porquê): o reflexo vermelho coaxial numa cena escura engana o
  auto-exposição — travar antes de capturar/operar.
- Preview, foto e quadros de vídeo recebem o mesmo ângulo de rotação da interface, para
  que o que o cirurgião vê, o que é salvo e o que o registro automático analisa estejam
  sempre na mesma orientação.
- **Limbo automático**: procura o círculo em que o brilho mais sobe de dentro para fora
  (íris escura → esclera clara), medido só nos arcos laterais de ±40° (3 h e 9 h), onde a
  pálpebra não cobre; depois ajusta um círculo aos pontos da borda. Roda em imagem cinza
  reduzida (160 px de largura no vídeo, 400 px na foto). O rastreio só trava depois de 2
  detecções seguidas do mesmo alvo e segura a trava por 2 falhas (uma piscada). Quadro de
  vídeo com mais de 0,5 s não serve: câmera parada ou interrompida conta como falha e
  solta a trava. Resultado
  com contraste baixo, ou com a borda vista de um lado só, é recusado, e o círculo fica
  onde estava. Testado só com olhos desenhados.
- CoreMotion com referência `.xArbitraryZVertical` (sem magnetômetro — centro cirúrgico
  tem metal demais). Com a câmera para baixo, a gravidade não informa rotação em torno
  do eixo óptico; a estabilização usa o **twist** (rotação em torno do eixo da câmera,
  por quaternion relativo a um baseline), com re-zero automático a cada ajuste manual.
- Toggles de segurança física: **180°** (inversão óptica do beam splitter) e inversão de
  sinal do horizonte/giro — verificáveis visualmente no aparelho.
- Dados no aparelho: `Documents/cases.json` e JPEGs em `Documents/references/`. O app não
  faz nenhuma chamada de rede (não há `URLSession` nem CloudKit no código). O caso só sai
  do iPhone quando o cirurgião exporta — AirDrop/folha de compartilhamento (local) ou
  iCloud Drive, que coloca o arquivo, com a foto do olho, num servidor da Apple. Escolha
  consciente sob LGPD.

## Estado ideal (ISA resumido)

| Critério | Estado |
|---|---|
| Compila para o simulador (olho sintético) | ✅ verificado 2026-12-03 (`BUILD SUCCEEDED`, Xcode 27.2, iPhone 17 Pro) |
| Testes de unidade | ✅ 40/40 passando (2026-12-03, Xcode 27.2) |
| Bundle reporta a versão do projeto (`CFBundleShortVersionString`) | ✅ verificado 2026-12-03 — o app compilado reporta 0.3.12 no simulador (`Info.plist` do bundle); o iPhone 12 Pro reporta 0.3.12, a versão instalada (`devicectl device info apps`) |
| Recusa registro com rotação fora da janela de busca | ✅ verificado — 137 casos de borda, todos com confiança baixa |
| Caso mínimo (nome + olho); eixo só no planejamento | ✅ implementado |
| Fluxo em 5 passos: referência → marcação → planejamento → cirurgia → resultado pós-op | ✅ implementado |
| Registro de validação por caso (passo 5): desvio no círculo de 180°, resumo na tela inicial, CSV | ✅ verificado 2026-12-03 — 5 testes (desvio, resumo, CSV, transferência, casos antigos) e simulador com `-demo-outcome` |
| Cirurgia gravada no caso (passo 4, **Gravar**): rotação aplicada, Auto aceito com confiança, giroscópio; oito colunas no CSV | ✅ verificado 2026-12-03 — testes (transferência, casos antigos, resumo, CSV) e simulador: Auto +8,0° (r=0,76) → Gravar → `cases.json` com `intraop` |
| Instalação e execução em iPhone 12 Pro (lâmpada) | ✅ v0.3.12 instalada e aberta 2026-12-03 por `devicectl` (pareamento + `xcodebuild -destination generic/platform=iOS -allowProvisioningUpdates`; processo em execução confirmado por `device info processes`); a primeira abertura exigiu confiar o perfil do desenvolvedor em Ajustes › Geral › VPN e Gerenciamento de Dispositivo; assinatura gratuita vence em 2026-12-10 (as reinstalações de 2026-12-03 não renovaram o prazo) |
| Instalação em iPhone 14 Pro (microscópio) | ⚠️ **parado na v0.3.5** — sem a correção da janela; assinatura também vencida; **reinstalar** |
| Orientação da câmera acompanha a interface | ✅ verificado em hardware |
| Estabilização por twist no eixo da câmera | ✅ verificado em hardware — overlay fica parado ao girar o iPhone |
| Transferência de caso entre iPhones (AirDrop e iCloud Drive) | ✅ verificada em campo, consultório → centro cirúrgico |
| Cópia do `.toricase` em `Documents/Inbox` apagada depois da importação; original do Importar intocado | ✅ verificado 2026-12-03 — teste de unidade (Inbox some; `InboxOld` e raiz ficam) |
| Foto de referência nivelada por gravidade, com trava de ±30° | ✅ implementado no app |
| Relatório pré-operatório como imagem compartilhável | ✅ implementado |
| Zoom por pinça na marcação | ✅ implementado |
| Cruz de meridianos 0–180°/90–270° (captura + cirurgia) | ✅ implementado |
| Anel de graus de 10 em 10° na captura e na marcação | ✅ verificado 2026-12-03 no simulador (olho sintético) |
| Rastreio do limbo ao vivo na captura; limbo detectado no disparo; botão **Detectar limbo** | ✅ verificado 2026-12-03 — 22 testes com olhos desenhados (pálpebra, ruído, pupila dilatada, quadro sem olho, câmera que para de entregar quadros) e simulador: o anel trava no olho deslocado, segue quando ele se move, e o círculo da marcação nasce no limbo |
| Marco de vaso só nasce de toque na foto (não de botão nem de arrasto curto) | ✅ verificado 2026-12-03 no simulador |
| Giro de 180° lembrado entre usos, um para a captura e outro para a cirurgia (0.3.12) | ✅ verificado 2026-12-03 no simulador, nas duas telas: ligado, app encerrado e reaberto, continua ligado (na captura o anel segue o olho girado). No iPhone 12 Pro a 0.3.12 está instalada; **falta conferir na tela do aparelho** |
| Imagem espelhada pela ótica (esquerda e direita trocadas) | ✅ lâmpada de fenda: **não espelha** — conferido em campo pelo Dr. Thiago em 2026-12-03 (texto impresso fica legível com o 180° ligado), então ali o giro de 180° basta. ⚠️ Microscópio: **não verificado**. O app não tem controle de espelho; se alguma ótica espelhar, o eixo 30° vira 150° e isso precisa ser tratado em toda a cadeia (tela, foto salva, rastreio, registro) antes do uso |
| Segunda leitura independente do caminho do aparelho (só código, sem executar) | ✅ feita 2026-12-03 — nenhum defeito crítico; dois achados corrigidos: anel verde sobre quadro parado (com teste que falhava antes e passa agora) e disparador que podia ficar preso se a foto não voltasse (sem teste próprio; no simulador o disparo continua salvando e abrindo a marcação) |
| Zoom inicial de 1,5× aplicado na câmera real | ⚠️ corrigido na 0.3.11, **não verificado no aparelho** — até a 0.3.10 o mostrador abria em 1,5×, mas a câmera só recebia o zoom quando o controle era tocado (o valor era definido antes de a câmera existir). Agora o zoom pedido é entregue assim que a câmera fica pronta: 2 testes, um deles falhava antes da correção. Falta ver na tela do iPhone se a captura já abre aproximada |
| Ícone próprio gerado por código (`Tools/GenerateAppIcon.swift`) | ✅ compilado no bundle |
| Horizonte por gravidade na lâmpada de fenda, com paciente | ⚠️ **não verificado** |
| Auto-registro em olho real (vasos de esclera de verdade) | ⚠️ **não verificado** — só olho sintético |
| Rastreio e detecção do limbo em olho real, na lâmpada de fenda | ⚠️ **não verificado** — só olho sintético; o caminho da câmera real nunca rodou. A conferir no aparelho: se o quadro de vídeo cobre o mesmo campo que a imagem na tela, o encaixe do anel quando a imagem 4:3 deixa faixas pretas (a conta tem teste, a tela nunca foi vista), aquecimento e fluidez no iPhone 12 Pro, e a luz da lâmpada de fenda |
| Olho virtual de bancada (`Tools/olho-virtual.html`): olho desenhado na tela do Mac, para apontar o iPhone e testar sem paciente | ✅ verificado 2026-12-03 **sem câmera** — imagens da página passadas pelo detector de limbo e pelo registro de vasos do app (mesmo código, compilado no Mac): limbo achado a menos de 1 px do desenhado, no centro e fora dele; giro de +10° lido como 9,99°, de −7,5° como −7,37°, de +10° com a imagem de cabeça para baixo como 10,01° e de +10° com pálpebras 35 % fechadas como 9,96°; olho fechado, nenhum limbo. Piscar a cada 1 s medido na página: uma piscada a cada 1000 ms, parando ao desligar ou zerar. ⚠️ **não verificado** com o iPhone apontado para a tela (foco, reflexo, listras e cintilação da tela) |
| Toggle 180° na ótica real do microscópio | ⚠️ implementado, **não verificado** na ótica |
| Deriva do giroscópio ao longo de uma cirurgia | ⚠️ **não medida** |
| Validação clínica vs marcação manual (≥ 40 olhos) | ⏳ pendente — 0 olhos registrados; o app agora coleta (passo 5) e exporta o CSV, protocolo no rodapé |

Desde a 0.3.8 o `Info.plist` gerado pelo XcodeGen lê `$(MARKETING_VERSION)` e
`$(CURRENT_PROJECT_VERSION)` dos build settings (até a 0.3.7 ficava fixo em **1.0**, com
a versão real só na mensagem do commit). O mesmo `project.yml` declara que o `.toricase`
é importado por cópia (`LSSupportsOpeningDocumentsInPlace = false`), que é o que o
código faz: lê o arquivo uma vez e grava o caso e a foto no próprio armazenamento.

## Registro automático (v2)

Fluxo na cirurgia: alinhe o círculo ao limbo (arrastar + pinça), depois toque em
**Auto** — o botão só existe quando o caso tem foto de referência. O algoritmo
(`VesselRegistration.swift`, sem dependências externas):

1. amostra um anel de 1,08–1,40× o raio do limbo nas duas imagens;
2. converte o padrão de vasos numa assinatura angular de 360 bins
   (resposta "vermelhidão" R − (G+B)/2, normalizada por anel contra iluminação);
3. correlaciona as assinaturas numa janela de **±15°** ao redor da rotação atual
   (a ciclotorção publicada chega a ±12°) com refinamento subgrau;
4. aplica a rotação só se a confiança for média/alta; senão avisa e mantém o manual;
5. **pico na borda da janela ⇒ confiança baixa, sempre.** Se a ciclotorção real cai
   fora dos ±15°, o pico encosta no limite e o número devolvido seria a borda, não um
   casamento: um caso medido daria **42,5° de erro aplicado em verde**. Acima de 15°
   não é ciclotorção fisiológica — é montagem girada ou círculo mal posto —, então a
   resposta honesta é recusar e pedir ajuste manual.

O algoritmo resolve **só a rotação** — centro e escala continuam por conta do cirurgião.
O ajuste manual é a verdade final; Auto é um assistente, como no VERION. Os testes de
unidade (`ToricAlignTests`) exigem recuperar rotações conhecidas de −12° a +12° com erro
≤ 0,75°, acertar com a janela de busca deslocada (centro em +6° para um olho a +9°),
devolver `nil` — não um palpite — em imagem sem textura, recusar toda rotação fora da
janela (137 casos de borda) e continuar aceitando registros bons dentro dela.

**Ponderar a correlação pelos marcos do cirurgião foi implementado, medido e removido.**
Em quatro rodadas de crítica cega não demonstrou ganho de precisão (empate dentro do
ruído em imagem sintética) e abriu três caminhos distintos para elevar indevidamente a
confiança: número de correlação acima de 1, promoção de grau e inflação da margem. Os
marcos seguem valendo como âncora visual para o ajuste manual — que é onde provaram
servir. Decisão de 2026-08-17, commit `e68aa1a`.

## Rodar

```bash
cd toric-align && xcodegen generate

# simulador
xcodebuild -project ToricAlign.xcodeproj -scheme ToricAlign \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' build

# testes: o alvo de teste não tem Info.plist próprio, o flag gera um
xcodebuild -project ToricAlign.xcodeproj -scheme ToricAlign \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  GENERATE_INFOPLIST_FILE=YES test
```

No iPhone físico: abrir `ToricAlign.xcodeproj` no Xcode, trocar o Team em
Signing & Capabilities (o `project.yml` já traz um `DEVELOPMENT_TEAM`), conectar o
aparelho e rodar. Com Apple ID gratuito o app para de abrir depois de 7 dias — reinstalar
pelo Xcode. Mínimo iOS 17, só iPhone, só paisagem.

No simulador não há câmera: o app desenha um **olho sintético** com vasos assimétricos, e
a tela de cirurgia ganha um slider roxo de "ciclotorção simulada" (±15°) para treinar o
registro sem paciente.

### Olho virtual de bancada

Para testar no iPhone de verdade sem paciente, abra `Tools/olho-virtual.html` no navegador
do Mac (duplo clique; arquivo único, sem internet) e aponte o iPhone para a tela como se
ela fosse o olho. O desenho é sempre o mesmo, com as cores e proporções do olho sintético
do simulador, e em volta dele fica um gabarito de graus fixo para conferir o anel do app.

- **Ciclotorção**: gira o olho de −30° a +30° (positivo = anti-horário, como no app). Tire
  a foto de referência em 0°, gire o olho na página e veja se o **Auto** da cirurgia lê o
  mesmo valor.
- **Movimento**: parado, tremor leve, deriva lenta e saltos de olhar, com o que o anel do
  app deve fazer em cada um. **Piscar**, **Fechar 2 s** e **Piscar a cada 1 s** (liga e
  desliga uma piscada por segundo) testam a pálpebra.
- **Imagem de cabeça para baixo**: gira a cena 180°, como a ótica da lâmpada de fenda,
  para testar com o 180° do app ligado.
- **Marcas da LIO tórica**: três pontos de cada lado no eixo escolhido, para o passo de
  alinhamento. A página mostra o eixo no olho e o eixo que aparece na tela depois do giro.
- **Tamanho real**: desenha o limbo com 12 mm, depois de calibrar a tela com uma régua.

Brilho da tela no máximo, sala com pouca luz e sem reflexo na tela. O que isto exercita é
o caminho do aparelho (câmera, foco, rastreio, registro) com resposta conhecida. Não
substitui olho real: tela tem brilho próprio e pode dar listras na imagem, e vaso, luz de
fenda e pálpebra de verdade só aparecem na lâmpada de fenda.

O ícone é gerado por código e versionado:

```bash
swift Tools/GenerateAppIcon.swift \
  ToricAlign/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon1024.png
```

Sai um PNG 1024×1024 — íris, anel-transferidor, eixo alvo verde a 105° e três marcos de
vasos: o próprio overlay cirúrgico virado marca.

## Validação (primeiros casos)

Marcar também com método habitual; fotografar o resultado final; medir desvio entre
eixo do app e eixo da LIO implantada; registrar média ± DP. Meta: ≤ 3° e
cilindro residual ≤ 0,50 D em ≥ 80% (benchmarks da literatura acima).

Desde a 0.3.8 esse registro vive no próprio app (passo 5 de cada caso) e sai pela tela
inicial em **Exportar CSV da validação** (`Services/Validation.swift`):

- uma linha por caso **com** resultado, em ordem de criação; caso sem eixo alvo sai com o
  desvio vazio (o número não existe, não é zero);
- dialeto do Excel em português: `;` separa, vírgula decimal, UTF-8 com BOM; datas
  `AAAA-MM-DD`; nome com `;` ou aspas vai entre aspas (RFC 4180);
- colunas: `id; paciente; olho; caso_criado_em; eixo_alvo; incisao; lio; eixo_final_lio;
  desvio_app; eixo_marca_manual; desvio_manual; cilindro_residual_d; medido_em; observacoes`
  e, desde a 0.3.9, as covariáveis da cirurgia (passo 4; vazias se **Gravar** não foi
  tocado): `rotacao_aplicada; auto_usado; auto_rotacao; auto_correlacao; auto_confianca;
  correcao_pos_auto; giroscopio; cirurgia_em`.
  `desvio_app` = eixo final − alvo e `desvio_manual` = marca manual − alvo, ambos
  assinados e dobrados em [−90°, +90°). `rotacao_aplicada` é o giro total do overlay
  (ciclotorção + montagem) em (−180°, 180°]; `correcao_pos_auto` = aplicada − proposta
  pelo Auto, o quanto o cirurgião corrigiu à mão depois do registro automático.

O CSV leva o nome do paciente como foi digitado no caso (nome ou iniciais) e sai pela
folha de compartilhamento — AirDrop, Arquivos/iCloud Drive, e-mail — por escolha do
cirurgião, como o `.toricase`. O resultado também viaja dentro do `.toricase`; arquivos
e `cases.json` gravados até a 0.3.7 continuam abrindo, com o resultado vazio (e os da
0.3.8, sem a cirurgia gravada).

No simulador, `-demo-case -demo-outcome` cria o caso Demo já com resultado (desvio
+2,5°, marca manual a −4°, cilindro 0,50 D) e fica na tela inicial com o resumo.
