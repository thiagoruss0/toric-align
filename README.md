# ToricAlign

App iPhone de auxílio à marcação do eixo de **LIO tórica** em cirurgia de catarata,
usando o iPhone acoplado ao **split beam MicroREC** (câmera traseira, paisagem) no
microscópio cirúrgico e na lâmpada de fenda.

> **Uso investigacional.** Ferramenta de auxílio — não substitui julgamento clínico
> nem biometria. Validar contra método padrão (caneta/Mendez) nos primeiros casos.
> Distribuição comercial exigiria registro como software-dispositivo médico (ANVISA).

Estado: **v0.3.10** (`MARKETING_VERSION`; último commit `a6a99b7`, v0.3.9, 2026-12-03).
iOS 17+, só iPhone, só paisagem, 16 testes de unidade.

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
   No mesmo painel: zoom (inicia em 1,5×), trava AE/AF, giro de 180° e inversão do sinal
   do horizonte. Depois do disparo o app vai direto para a marcação.
2. **Marcação** — ajustar o círculo do limbo (arrastar = centro, slider = raio, **pinça =
   zoom da visualização**, que não altera a foto salva) e marcar até 6 **vasos
   perilímbicos/episclerais** (a íris dilata na cirurgia — preferir vasos!). Tocar de novo
   sobre um marco o remove. O eixo alvo só aparece aqui se já tiver vindo do planejamento.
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
| Testes de unidade | ✅ 16/16 passando (2026-12-03, Xcode 27.2) |
| Bundle reporta a versão do projeto (`CFBundleShortVersionString`) | ✅ verificado 2026-12-03 — o app compilado reporta 0.3.10 no simulador (0.3.9 no aparelho) |
| Recusa registro com rotação fora da janela de busca | ✅ verificado — 137 casos de borda, todos com confiança baixa |
| Caso mínimo (nome + olho); eixo só no planejamento | ✅ implementado |
| Fluxo em 5 passos: referência → marcação → planejamento → cirurgia → resultado pós-op | ✅ implementado |
| Registro de validação por caso (passo 5): desvio no círculo de 180°, resumo na tela inicial, CSV | ✅ verificado 2026-12-03 — 5 testes (desvio, resumo, CSV, transferência, casos antigos) e simulador com `-demo-outcome` |
| Cirurgia gravada no caso (passo 4, **Gravar**): rotação aplicada, Auto aceito com confiança, giroscópio; oito colunas no CSV | ✅ verificado 2026-12-03 — testes (transferência, casos antigos, resumo, CSV) e simulador: Auto +8,0° (r=0,76) → Gravar → `cases.json` com `intraop` |
| Instalação e execução em iPhone 12 Pro (lâmpada) | ✅ v0.3.9 instalada 2026-12-03 por `devicectl` (pareamento + `xcodebuild -destination generic/platform=iOS -allowProvisioningUpdates`); abrir exige confiar o perfil do desenvolvedor em Ajustes na primeira vez; assinatura gratuita vence em 7 dias |
| Instalação em iPhone 14 Pro (microscópio) | ⚠️ **parado na v0.3.5** — sem a correção da janela; assinatura também vencida; **reinstalar** |
| Orientação da câmera acompanha a interface | ✅ verificado em hardware |
| Estabilização por twist no eixo da câmera | ✅ verificado em hardware — overlay fica parado ao girar o iPhone |
| Transferência de caso entre iPhones (AirDrop e iCloud Drive) | ✅ verificada em campo, consultório → centro cirúrgico |
| Cópia do `.toricase` em `Documents/Inbox` apagada depois da importação; original do Importar intocado | ✅ verificado 2026-12-03 — teste de unidade (Inbox some; `InboxOld` e raiz ficam) |
| Foto de referência nivelada por gravidade, com trava de ±30° | ✅ implementado no app |
| Relatório pré-operatório como imagem compartilhável | ✅ implementado |
| Zoom por pinça na marcação | ✅ implementado |
| Cruz de meridianos 0–180°/90–270° (captura + cirurgia) | ✅ implementado |
| Ícone próprio gerado por código (`Tools/GenerateAppIcon.swift`) | ✅ compilado no bundle |
| Horizonte por gravidade na lâmpada de fenda, com paciente | ⚠️ **não verificado** |
| Auto-registro em olho real (vasos de esclera de verdade) | ⚠️ **não verificado** — só olho sintético |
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

# testes (10/10): o alvo de teste não tem Info.plist próprio, o flag gera um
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
