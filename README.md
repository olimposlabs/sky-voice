# Sky Voice

O Sky Voice 1.4.0 é um leitor de texto nativo para macOS. Cole ou digite uma resposta, escolha uma voz e ouça a leitura em português. Ao terminar, o app salva **um arquivo WAV por leitura manual**. Abra esse arquivo para ouvir novamente sem gerar áudio nem gastar créditos. A CLI `sky-voice` gera os mesmos WAVs para uso em scripts e serviços. [Avisos locais](#avisos-locais-de-agentes) para Claude Code e Codex podem ser ativados por projeto.

O Sky Voice é propriedade da **Olimpos Labs**. O código do Sky Voice foi gerado com Skydive e Codex usando apenas comandos de voz. A versão original foi criada no Codex com “Astra 3 no Ultra” (`gpt-6.3-astra`, nível de raciocínio Ultra). A implementação usa Swift, AppKit, AVFoundation e AudioToolbox.

| Modo | Onde ocorre a síntese | Como começar | Velocidade |
| --- | --- | --- | --- |
| **Neste Mac** (padrão) | No próprio Mac, sem conta ou conexão | **Ler** ou ⌘↩ | 0,50× a 2,00× |
| **API da OpenAI** | Na OpenAI, com possível cobrança | **Ler com OpenAI** | 0,50× a 2,00× na reprodução |
| **ElevenLabs** | Na ElevenLabs, com consumo de créditos | **Ler com ElevenLabs** | 0,70× a 1,20× na geração |

**Privacidade.** O WAV contém a leitura em voz alta de todo o texto. Antes de começar, confira se você quer manter essa gravação em Documentos. Mesmo no modo local, o arquivo pode entrar em sincronizações e cópias de segurança do Mac. Nos modos de nuvem, o texto também sai do computador quando você inicia a leitura.

## Instalação e compilação

### Se você já tem o pacote

Use um Mac com macOS 14 ou posterior e um pacote compatível com o processador do Mac. A versão de teste foi compilada para Apple Silicon. Abra **Sky Voice.app** pelo Finder. Se preferir, copie o pacote para a pasta Aplicativos. A execução usa os frameworks do sistema e dispensa pacotes de terceiros.

O pacote gerado pelos scripts tem assinatura local ad hoc. Ele não tem assinatura de distribuição ou notarização. Se um pacote vindo de outro Mac for bloqueado, confira a procedência do código e compile localmente. Mantenha as proteções de segurança do macOS ativas.

### Se você tem os fontes

O repositório contém o código, os testes e os scripts. Para gerar o pacote, use as ferramentas de linha de comando da Apple com um SDK compatível. O projeto foi testado com Swift 6.3.3 em modo de linguagem Swift 5. É possível conferir as ferramentas já disponíveis no Terminal.

```sh
swiftc --version
xcrun --sdk macosx --show-sdk-path
command -v plutil iconutil codesign
```

Na raiz do projeto, escolha uma das formas de compilação.

| Comando | Resultado |
| --- | --- |
| `./scripts/build.sh` | Cria ou atualiza `Sky Voice.app` na raiz. Use se esse pacote estiver fechado. |
| `./scripts/build.sh --separate` | Gera `build/Sky Voice.app`. |
| `./scripts/build.sh --output-dir build/revisao` | Gera `build/revisao/Sky Voice.app`. |

O script valida o `Info.plist`, gera o ícone a partir de `scripts/Icon.swift`, compila a interface e a CLI para a arquitetura atual, monta o pacote e verifica a assinatura. Para passar a usar uma nova compilação, termine a leitura atual, aguarde o salvamento, encerre a versão anterior e abra o novo pacote. A versão aparece em **Sky Voice → Sobre o Sky Voice**.

## Primeira leitura

1. Abra o app. Ele começa em **Neste Mac**, com o editor vazio. A área de transferência só é lida quando você pede para colar.
2. Cole com **⌘V** ou com o botão **Colar**. O conteúdo substitui a seleção ou entra na posição do cursor. Para substituir tudo, use **⌘A** no editor antes de colar.
3. Escolha a voz e ajuste a velocidade. Clique no valor para voltar a **1,00×**. Nos modos de nuvem, selecione o provedor, abra a aba **Configuração** e informe a chave no campo protegido. Volte à aba **Leitura** para usar a mesma chave durante a sessão.
4. Confira o conteúdo inteiro. A leitura abrange todo o editor, mesmo quando há uma seleção. Clique no botão de leitura do modo desejado.
5. Use **Pausar** e **Retomar** para continuar da mesma posição. **Parar** interrompe a leitura e descarta os trechos acumulados. Para editar o texto ou mudar as opções, primeiro pare a leitura.
6. No fim, aguarde **Salvando áudio…**. Confira o caminho exibido no rodapé e use **Mostrar no Finder** para selecionar o arquivo.

| Atalho | Ação |
| --- | --- |
| ⌘V | Colar no campo em foco |
| ⌘↩ | Iniciar a leitura somente em Neste Mac |
| ⌘P | Pausar ou retomar |
| ⌘. | Parar |
| ⌘, | Abrir a aba Configuração |
| ⌘Z | Desfazer uma edição do texto |
| ⌘W ou ⌘Q | Fechar a janela ou encerrar a sessão |

**Limpar** apaga o texto do editor. Os WAVs concluídos continuam na pasta. Fechar durante uma leitura a interrompe. Se o áudio já terminou e o app está gravando o arquivo, o fechamento normal aguarda o resultado. Uma falha de gravação mantém a janela aberta para mostrar o erro.

## Linha de comando

O comando `sky-voice` está incluído no pacote compilado. Ele funciona diretamente no Terminal ou em um processo filho. Cada chamada de `render` sintetiza e grava um WAV completo, sem abrir a janela ou tocar o áudio. A CLI tem credenciais e execução próprias, independentes da interface.

```sh
./scripts/build.sh --separate
cli='./build/Sky Voice.app/Contents/MacOS/sky-voice'
"$cli" --help
"$cli" voices --provider local
printf '%s\n' 'Olá! Esta é uma demonstração do Sky Voice.' |
  "$cli" render --output-dir ./build/audios
```

| Comando | Entrada e saída |
| --- | --- |
| `--help` | Mostra a lista de comandos e opções em `stdout`. |
| `voices` | Lista vozes locais ou do catálogo embutido em um array JSON. Cada item tem `id` e `name`. As vozes locais incluem `language`. Uma lista vazia indica que nenhuma voz em português está instalada. A consulta funciona offline para todos os provedores. |
| `render` | Lê texto UTF-8 de até 1 MiB e aguarda a gravação. Devolve uma linha JSON com a chave `path`, cujo valor é o caminho absoluto do WAV. |
| `speak` | Lê a mesma entrada UTF-8 e toca pela voz local do Mac. Aguarda o fim da fala, com `stdout` vazio. Use para ouvir uma resposta sem precisar de WAV. |
| `alert --agent claude\|codex [--project RÓTULO]` | Recebe o JSON de um hook por `stdin`. Envia o aviso ao app já aberto quando a recepção está ativada. O hook do Codex recebe `{}` em `stdout`. |

| Opção | Valor e comportamento |
| --- | --- |
| `--provider` | `local` (padrão), `openai` ou `elevenlabs`. Disponível em `voices` e `render`. |
| `--voice ID` | Opção de `render` e `speak`. Use um `id` listado por `voices` ou, em `render` com ElevenLabs, um ID próprio do serviço. O padrão é a primeira voz do provedor. |
| `--speed VALOR` | `0.5` a `2.0` no modo local, `0.7` a `1.2` na ElevenLabs. O padrão é `1.0`. O WAV da OpenAI preserva o ritmo da geração e essa opção é rejeitada nesse provedor. |
| `--model ID` | Somente na ElevenLabs. Aceita `eleven_multilingual_v2` (padrão) ou `eleven_flash_v2_5`. |
| `--input ARQUIVO` | Arquivo de texto comum. O valor `-` (padrão) lê `stdin` até o fim. |
| `--output-dir PASTA` | Diretório de gravação. O padrão é `~/Documents/Skydive/Sky Voice`. A CLI cria a pasta ao salvar e usa um nome exclusivo. |
| `--allow-network` | Obrigatório em `render` com OpenAI ou ElevenLabs. Autoriza o envio do texto e a possível cobrança ou o consumo de créditos. |
| `--key-fd N` | Obrigatório em `render` online. Use um descritor herdado maior que 2, aberto para leitura em um pipe ou arquivo comum. A CLI aguarda até 10 segundos pelo conteúdo completo e aceita até 4 KiB em UTF-8, com uma chave ASCII e quebra de linha final opcional. |
| `--timing` | Opção de `render` e `speak`. Escreve uma linha JSON por etapa em `stderr`, com `stage` e `elapsed_ms` desde a entrada no comando. |

Passe a chave diretamente de um gerenciador de segredos ou do serviço chamador por um pipe herdado. Termine a escrita e feche a ponta de envio para sinalizar o fim da chave. Mantenha o valor fora de argumentos, prompts, logs, arquivos versionados e IDs de voz. O exemplo pressupõe que o chamador já passou o descritor `3`.

```sh
"$cli" render --provider openai --voice cedar --input ./texto.txt \
  --output-dir ./build/audios --allow-network --key-fd 3

"$cli" render --provider elevenlabs --model eleven_flash_v2_5 --speed 1.10 \
  --input ./texto.txt --output-dir ./build/audios --allow-network --key-fd 3
```

Antes de chamar um provedor online, confira o texto inteiro e a autorização para enviá-lo. O Sky Voice escreve o aviso de envio e custos em `stderr` antes do primeiro pedido. Cada trecho pode gerar cobrança. A saída em JSON preserva o caminho devolvido pelo macOS. Caracteres acentuados podem ter uma representação Unicode diferente da entrada e continuar apontando para a mesma pasta. Trate o caminho como um identificador de arquivo e use a identidade do arquivo no sistema quando precisar comparar destinos.

| Código de saída | Resultado |
| --- | --- |
| `0` | O comando concluiu. Em `render`, a gravação está no caminho devolvido. |
| `2` | Comando, opção, entrada ou chave fornecida incompatível. Inclui a ausência de autorização para usar rede. |
| `3` | Erro de síntese, resposta inválida ou falha de validação de áudio. Inclui rejeição da chave pelo provedor. |
| `4` | Erro ao gravar o arquivo ou escrever a saída da CLI. |
| `130` | Operação interrompida com Ctrl+C ou `SIGINT`. |

Os erros vão para `stderr` com uma mensagem em português sem repetir argumentos, chaves, texto ou respostas brutas do provedor. Trate `stdout` como saída de sucesso e confira o código de saída antes de interpretar o JSON. Se a gravação terminar e a escrita em `stdout` falhar, o WAV já concluído permanece na pasta.

## Uso para IAs

Use um executor macOS 14 ou posterior com Git e as ferramentas de linha de comando da Apple já disponíveis. Clone o repositório e compile a versão 1.4.0 ou posterior. As chamadas abaixo usam apenas a síntese local.

```sh
git clone https://github.com/olimposlabs/sky-voice.git
cd sky-voice
./scripts/build.sh --separate
cli='./build/Sky Voice.app/Contents/MacOS/sky-voice'
"$cli" voices --provider local
printf '%s\n' 'Este é um teste local de integração.' |
  "$cli" render --provider local --input - --output-dir ./build/audios
```

Em um serviço, execute o binário como subprocesso e passe as opções como argumentos separados. Defina o provedor, o diretório de saída e os descritores no serviço. Para pedidos de terceiros, receba o texto por `stdin` e mantenha os caminhos de arquivo sob controle do serviço. Feche a entrada, leia `stdout` e `stderr` separadamente e confira o código de saída. Se a chamada concluir, abra o arquivo indicado por `path`. A leitura local dispensa credenciais. Para OpenAI ou ElevenLabs, peça autorização para enviar o texto e gerar custos, use `--allow-network` e faça o processo chamador encaminhar a chave por um descritor separado. Preserve a privacidade do texto, do caminho retornado e do WAV também nos logs, backups e registros do agente.

Para quem mantém o código, um `AGENTS.md` é uma convenção opcional para concentrar instruções de colaboração, compilação e testes. Para agentes que só consomem o Sky Voice, o README descreve a integração e a CLI oferece `--help` e saídas estruturadas. [Convenção AGENTS.md](https://agents.md/)

## Latência da resposta por voz

Quando a resposta já estiver pronta e o objetivo for ouvi-la, use `speak` com o app fechado. O comando usa a voz local e começa a falar sem precisar montar ou gravar um WAV. Use `render` quando precisar guardar ou reutilizar o áudio. Execute uma fala por vez.

```sh
printf '%s\n' 'O relatório ficou pronto.' | "$cli" speak --timing
```

Para separar as etapas, registre no chamador a hora do pedido ao agente e a hora em que o texto completo está pronto para o Sky Voice. A diferença inclui o trabalho do agente e das ferramentas que ele tiver usado. Depois, use as marcas da CLI para medir a parte local. `speak` mede `entrada_lida`, `primeira_palavra` e `fala_concluida`. `render` mede `entrada_lida`, `sintese_pronta` e `wav_pronto`. O chamador pode registrar separadamente a inicialização da CLI e, no fluxo com WAV, do reprodutor.

`primeira_palavra` vem do callback de fala do macOS. O tempo do dispositivo de saída, como fones Bluetooth, fica fora dessa medição. Os dois comandos validam o texto completo antes da síntese. Se o agente ainda estiver gerando a resposta ou mantiver o pipe aberto, `speak` aguarda o fim dessa entrada. Os eventos de tempo contêm apenas o nome da etapa e a duração.

## Avisos locais de agentes

Abra uma única instância do Sky Voice e escolha **Avisos → Ativar avisos locais**. A recepção começa desativada em cada abertura. Ela usa a primeira voz em português disponível no Mac, mesmo se o editor estiver configurado para OpenAI ou ElevenLabs.

No projeto em que quiser ouvir avisos, acrescente os hooks abaixo ao arquivo indicado, preservando os hooks existentes. Use o caminho absoluto para `sky-voice` dentro do pacote compilado. Mantenha o caminho entre aspas simples para o shell usá-lo literalmente. Se o caminho contiver apóstrofo, aplique o escape de shell e de JSON antes de colá-lo. Escolha um rótulo curto apropriado para ser ouvido por quem estiver perto ou omita `--project`. Para ouvir apenas pedidos de atenção, configure somente `PermissionRequest`.

### Claude Code

Use `.claude/settings.local.json` na raiz do projeto. `Stop` informa que terminou uma resposta. `PermissionRequest` observa pedidos de aprovação e deixa a decisão para o usuário. Se quiser acompanhar perguntas enviadas como notificação, use também `Notification` com o matcher `elicitation_dialog|elicitation_url_dialog|agent_needs_input`. [Referência de hooks do Claude Code](https://code.claude.com/docs/en/hooks)

```json
{
  "hooks": {
    "Stop": [{"hooks": [{
      "type": "command",
      "command": "'/caminho/Sky Voice.app/Contents/MacOS/sky-voice' alert --agent claude --project 'Projeto Piloto'",
      "timeout": 5
    }]}],
    "PermissionRequest": [{"hooks": [{
      "type": "command",
      "command": "'/caminho/Sky Voice.app/Contents/MacOS/sky-voice' alert --agent claude --project 'Projeto Piloto'",
      "timeout": 5
    }]}]
  }
}
```

### Codex

Use `.codex/hooks.json` na raiz de um projeto confiável. Revise e autorize o hook na interface do Codex quando solicitado. O adaptador devolve `{}` e deixa as decisões de conclusão e aprovação com o Codex. [Referência de hooks do Codex](https://learn.chatgpt.com/docs/hooks)

```json
{
  "hooks": {
    "Stop": [{"hooks": [{
      "type": "command",
      "command": "'/caminho/Sky Voice.app/Contents/MacOS/sky-voice' alert --agent codex --project 'Projeto Piloto'",
      "timeout": 5
    }]}],
    "PermissionRequest": [{"hooks": [{
      "type": "command",
      "command": "'/caminho/Sky Voice.app/Contents/MacOS/sky-voice' alert --agent codex --project 'Projeto Piloto'",
      "timeout": 5
    }]}]
  }
}
```

### Fila, privacidade e teste rápido

- A fila usa uma janela de 150 ms para agrupar conclusões e prioriza pedidos de atenção que ainda aguardam reprodução. Uma leitura manual pausa o aviso em andamento, que retoma quando o leitor voltar a ficar livre. Use **Silenciar e limpar fila** para descartar o áudio atual e os avisos pendentes. Desmarque **Ativar avisos locais** para parar de receber eventos. Remova os hooks acrescidos para desativar a integração no projeto.
- O adaptador lê até 1 MiB de JSON por até um segundo. Só envia pelo socket do usuário a origem, o tipo de evento, hashes dos identificadores necessários para deduplicação e o rótulo opcional. A função usa síntese local e dispensa rede e credenciais. Nenhum prompt, caminho de projeto, argumento de ferramenta ou transcrição é encaminhado ao app. Use rótulos que possam ser falados em público.
- O socket tem acesso restrito à conta do macOS. A escolha de projetos é feita nos hooks que você ativa. Processos da mesma conta podem enviar avisos, e a interface trata esses eventos apenas como mensagens para reprodução.
- A fila aceita até 16 avisos pendentes. Eventos iguais são suprimidos por até cinco minutos quando o hook traz um identificador de ocorrência. Sem esse identificador, aplica-se uma janela de três segundos por sessão e tipo. O app fechado, a recepção desativada e a fila cheia podem descartar avisos. O evento `Stop` indica o fim de uma resposta. A execução de tarefas em segundo plano e a resolução de pedidos de atenção têm ciclos próprios.
- O app mantém em memória o áudio do último aviso concluído de até 4 MiB. **Avisos → Salvar último aviso** grava esse áudio no destino padrão da interface, com as mesmas proteções dos outros WAVs. Desativar a recepção ou fechar o app descarta a fila e o último áudio em memória.

Para verificar a recepção sem editar a configuração de um agente, ative os avisos no app aberto e envie este evento sintético de um diretório temporário. Use o caminho absoluto do binário no lugar do exemplo.

```sh
cli='/caminho/Sky Voice.app/Contents/MacOS/sky-voice'
printf '%s\n' '{"hook_event_name":"Stop","session_id":"teste-local"}' |
  "$cli" alert --agent claude --project 'Teste local'
```

## Onde encontrar e reutilizar os áudios

A pasta padrão é **`~/Documents/Skydive/Sky Voice`**. O símbolo `~` representa a pasta pessoal da conta atual. O app cria a pasta quando precisa salvar. Se o macOS solicitar acesso a Documentos, a gravação depende dessa permissão.

- No Finder, use **⇧⌘G** e cole o caminho acima. Você também pode clicar em **Mostrar no Finder** logo após a conclusão.
- Cada nome tem a forma `Sky Voice - <UUID>.wav`. O identificador aleatório independe do texto, da voz, da conta e da chave. Ordene por data de criação para achar a última leitura. O app não substitui arquivos existentes.
- Pressione **Espaço** no Finder para ouvir com a Visualização Rápida ou abra o arquivo em um reprodutor compatível com WAV. Assim você pode ouvir novamente sem conexão e sem um novo pedido. Clicar em **Ler** no app gera outra leitura e, se ela terminar, outro arquivo.
- Para excluir, mover, renomear ou compartilhar, use o Finder. Não há histórico pesquisável, exclusão automática nem deduplicação. Ao compartilhar o áudio, considere o conteúdo falado e os direitos de uso da voz.

### Formato e integridade

O arquivo final é um WAV PCM de 16 bits, mono, com um único cabeçalho e as amostras em ordem. Não inclui transcrição, texto do editor, chave, ID da voz nem etiquetas do MP3. O sistema de arquivos mantém atributos normais, como data e tamanho.

| Origem | O que entra no WAV |
| --- | --- |
| Neste Mac | O mesmo áudio local usado na reprodução, na taxa da voz. A velocidade escolhida já faz parte do som. |
| OpenAI | Amostras originais a 24 kHz, depois da conferência da transcrição. A velocidade selecionada no app é aplicada apenas ao ouvir. O WAV mantém o ritmo gerado pela API. |
| ElevenLabs | Cada MP3 é decodificado em PCM a 44,1 kHz, sem copiar os metadados. O WAV mantém a velocidade pedida ao serviço. |

O app aguarda o fim da reprodução do último trecho. Se você parar, a conexão falhar, o áudio for inválido, a reprodução falhar ou a transcrição da OpenAI divergir, não há arquivo final daquela leitura. Isso também vale quando trechos anteriores já tocaram.

Após a conclusão, o Sky Voice monta o WAV em um temporário privado e usa o mesmo descritor de pasta para criar, renomear e limpar o arquivo. A renomeação é exclusiva e ocorre após a sincronização da escrita. Em caso de colisão, o app tenta novos identificadores, até oito tentativas.

Escolha uma pasta que pertença à conta atual, com gravação reservada ao proprietário e sem permissões adicionais de acesso em listas ACL. O destino final precisa ser uma pasta real. Use uma localização que você controla. Uma falha normal remove o temporário. Uma interrupção abrupta do processo ou do sistema durante a escrita pode deixar um temporário oculto e privado.

## Vozes e serviços

### Neste Mac

As vozes são da Apple, instaladas em português. O app exclui vozes pessoais e extensões de terceiros, prioriza as vozes comuns do Brasil e favorece versões Premium e Aprimorada. Experimente **Luciana** para português brasileiro ou **Joana** para português europeu, se disponíveis. O app não baixa vozes.

A síntese prepara a leitura em memória antes de começar a tocar. Textos longos podem levar mais tempo. O destaque acompanha os marcadores fornecidos pela voz. Quando eles não estão disponíveis, a posição é estimada. Se a lista estiver vazia, verifique a disponibilidade de vozes em português nos ajustes de acessibilidade do macOS.

### API da OpenAI

**Ler com OpenAI** envia o texto à OpenAI e pode gerar custos. A interface e a CLI usam `gpt-realtime-2.1-mini`, a opção Realtime de menor tarifa na tabela consultada em 18/12/2026. **Marin** é a voz inicial e **Cedar** é outra opção. A tabela publica tarifas por modelo e modalidade, sem preços separados por voz. O nível gratuito consta como indisponível para esse modelo. A execução depende do acesso do projeto da API e dos limites da conta. [Modelo e disponibilidade](https://developers.openai.com/api/docs/models/gpt-realtime-2.1-mini)

| Modelo | Entrada de texto por milhão de tokens | Saída de áudio por milhão de tokens |
| --- | ---: | ---: |
| `gpt-realtime-2.1-mini` | US$ 0,60 | US$ 20,00 |
| `gpt-realtime-2.1` | US$ 4,00 | US$ 64,00 |
| `gpt-audio-1.5` (Chat Completions) | US$ 2,50 | US$ 64,00 |

Na Realtime Mini, a saída de texto tem tarifa publicada de US$ 2,40 por milhão de tokens. A interface e o `stderr` da CLI mostram as tarifas de referência de entrada de texto e saída de áudio antes do envio. Cada trecho inclui as instruções de narração. A cobrança depende do uso efetivo de tokens. [Tarifas da OpenAI](https://developers.openai.com/api/docs/pricing) · [Medição de uso](https://developers.openai.com/api/docs/guides/voice-latency-cost?voice-api=realtime)

Os modelos `tts-1`, `tts-1-hd` e `gpt-4o-mini-tts` têm encerramento anunciado para **6 de janeiro de 2027**. Desde a versão 1.2, o Sky Voice usa a Realtime API, o caminho indicado para a substituição. O modelo da Realtime Mini é incompatível com `/v1/audio/speech`. A interface e a CLI mantêm o modelo fixo, sem troca automática em caso de falha. [Guia de voz da OpenAI](https://developers.openai.com/api/docs/guides/text-to-speech) · [Desativações](https://developers.openai.com/api/docs/deprecations)

O app cria uma [conexão WebSocket](https://developers.openai.com/api/docs/guides/voice-websockets?api=realtime) por trecho em `wss://api.openai.com/v1/realtime?model=gpt-realtime-2.1-mini`. Ele envia o texto separado das instruções de narração em português brasileiro, sem usar microfone, histórico ou ferramentas. O modelo é orientado a narrar inclusive perguntas e comandos, sem respondê-los.

Antes de tocar, o app reúne os [eventos de áudio e transcrição](https://developers.openai.com/api/docs/guides/realtime-conversations#working-with-audio-output-from-a-websocket), exige uma resposta concluída e compara a transcrição do próprio modelo com o original. A comparação leva em conta ordem, acentos, palavras repetidas, negações e números. Tolera diferenças de maiúsculas, espaços e pontuação comum.

**A voz é gerada por IA e a fidelidade não é garantida.** A comparação não escuta o áudio. Pronúncias e diferenças de pontuação podem passar despercebidas. Uma leitura correta também pode ser bloqueada se o serviço escrever “dez” no lugar de “10”. Se faltar a transcrição ou ela divergir, o app interrompe a leitura, não toca o trecho afetado e descarta o conjunto. Para evitar novo envio, escolha **Neste Mac** e inicie uma leitura local.

### ElevenLabs

**Ler com ElevenLabs** envia o texto à ElevenLabs e consome créditos. Use uma chave com permissão para síntese. Escolha **Sarah**, **George**, **Charlotte** ou **Daniel**. A lista é incluída no código. Abrir o menu não consulta sua conta.

Para uma voz específica disponível na conta, escolha **Outra voz por ID…** e cole somente o identificador em **ID da voz**. Ele entra no caminho da URL. O formulário e o cliente bloqueiam valores iguais à chave da sessão ou iniciados por `sk_` ou `sk-`, inclusive com maiúsculas e espaços externos. **Apagar chave** também remove o ID suspeito. A proteção não identifica todos os formatos possíveis de chave.

| Modelo | Uso sugerido | Português |
| --- | --- | --- |
| **Multilingual v2 · Qualidade** | Narração e textos longos | Detecta o idioma pelo texto. Frases muito curtas podem ser ambíguas. |
| **Flash v2.5 · Rapidez** | Começar a ouvir mais cedo | O app pede explicitamente o idioma `pt`. |

A disponibilidade e o sotaque dependem da voz, do modelo e da conta. O app usa `POST https://api.elevenlabs.io/v1/text-to-speech/{voice_id}`, autenticação pelo cabeçalho `xi-api-key`, modelo `eleven_multilingual_v2` ou `eleven_flash_v2_5` e formato `mp3_44100_128`. O cliente verifica o formato e a decodificação. A ElevenLabs não passa pela comparação de transcrição usada na OpenAI.

## Custos e privacidade

- A síntese local dispensa uma API paga. Consulte os limites, as permissões e a cobrança na sua conta antes de escolher um serviço externo. O app não calcula preços ou créditos antecipadamente.
- A geração online começa pelo botão específico do serviço, na aba **Leitura**, ou pelo comando `render` com autorização explícita. O atalho de iniciar leitura é exclusivo do modo local.
- Cada trecho gera um pedido. Os limites usados pelo app são 720 bytes UTF-8 para a OpenAI e 1.800 para a ElevenLabs. A divisão favorece frases e quebras de linha e preserva caracteres compostos. O app destaca o trecho atual. Pode haver pausas entre trechos.
- **Pausar** impede o próximo pedido. Um pedido em andamento pode terminar e o áudio aguarda **Retomar**. **Parar** cancela a tarefa ativa e impede novos pedidos. O serviço ainda pode cobrar pelo que recebeu, mesmo se não houver reprodução ou arquivo salvo. Não há nova tentativa automática nem troca automática de serviço.
- Na interface, a chave fica na memória da sessão. Para descartá-la, pare a leitura e use **Configuração → Apagar chave**, troque de modo ou encerre o app. Na CLI, o descritor entrega a chave ao processo que autentica os pedidos. O filtro de texto bloqueia a chave ativa e padrões reconhecíveis de chaves, também antes de dividir o texto em trechos. Outros formatos, credenciais de outros serviços e dados pessoais exigem cuidado de quem fornece o texto. A área de transferência é independente do app.
- As conexões usam sessões efêmeras, com credenciais nos cabeçalhos e sem armazenamento de cookies ou cache de respostas. O cliente recusa redirecionamentos e omite o conteúdo bruto de erros. A ElevenLabs tem limites de 16 MiB por resposta de áudio e 64 KiB para o corpo de erro. O MP3 é conferido antes de chegar ao reprodutor ou ao arquivo. Na OpenAI, além do limite de áudio, cada evento tem limite de 2 MiB e a transcrição final tem limite de 8 KiB. O tratamento de dados recebido pelo provedor depende das condições e configurações da conta.
- O app não cria arquivos de texto ou registros de chaves. **Os WAVs são persistentes e contêm a fala.** Os arquivos são criados com permissões de leitura e escrita apenas para o proprietário (`0600`). Não há criptografia própria do app. Verifique permissões, sincronização de Documentos e backups antes de narrar dados confidenciais.

## Limitações e solução de problemas

| Situação | O que verificar |
| --- | --- |
| Ler está desabilitado | Confira o conteúdo e a voz na aba Leitura, a chave do serviço na aba Configuração e, quando aplicável, o ID da voz. |
| Interrupção por transcrição | Confira números e nomes. O aviso indica o trecho em leituras longas. A voz local evita enviar o texto novamente. |
| Falha na API | Confira conexão, acesso ao modelo, chave, limites e créditos. A OpenAI tem prazo de espera de 120 segundos por trecho. |
| Áudio não salvo | Confira o caminho mostrado, o espaço livre e a permissão de Documentos em Privacidade e Segurança. Verifique se o destino é uma pasta gravável. Corrija a causa antes de repetir a leitura, pois uma nova geração pode ter custo. |
| Leitura muito longa | Divida o texto em leituras menores. A entrada é limitada a 1 MiB em UTF-8. O conjunto de áudios recebidos e o total de amostras PCM no WAV têm limite de 256 MiB por leitura. Cada trecho da OpenAI admite até 24 MiB de PCM e cada MP3 da ElevenLabs até 64 MiB após decodificação. |
| Pausas ou pronúncia irregular | A qualidade varia entre vozes e serviços. O app não remove silêncios da síntese. O decodificador detecta quadros MP3 incompletos, mas não consegue identificar a ausência de quadros inteiros sem uma referência de duração. |

## Testes

Execute na raiz do projeto, com as mesmas ferramentas usadas para compilar.

```sh
./scripts/test.sh --mocks
./scripts/test.sh
```

A primeira opção usa dados sintéticos, incluindo PCM, WAV e MP3, transportes em memória e reprodutores simulados. A segunda acrescenta síntese local de uma frase de demonstração com vozes da Apple em português. Os testes usam pastas temporárias em `.build/` e, para o socket de avisos, em `/tmp`. Eles dispensam credenciais e chamadas às APIs. O executável de testes é compilado sem `LiveTransport.swift` e roda sem abrir o app ou configurar hooks de agentes.

| Área | Cobertura |
| --- | --- |
| Áudio e arquivos | Reabertura e leitura dos WAVs dos três modos com AVFoundation, comparação das amostras, MP3 mono e estéreo, ordem de trechos, remoção de ID3, nomes exclusivos, permissões, colisões, destino inválido, cancelamento e limpeza de temporários. |
| Conclusão da leitura | Um único arquivo para vários trechos. Nenhum arquivo ao parar, receber evento atrasado, falhar a reprodução ou divergir a transcrição, inclusive depois de um trecho reproduzido. |
| Interface | Controles reais do AppKit em memória. Abas, avisos, retenção da chave ao voltar à leitura e descarte ao apagar, trocar de provedor ou encerrar. Um ID suspeito da ElevenLabs é bloqueado no formulário e no cliente. Um ID válido aciona o transporte simulado. |
| Linha de comando | Ajuda, vozes, argumentos, texto de arquivo e `stdin`, autorização da rede, chave por descritor, WAV e JSON nos três modos, fala direta simulada, marcas de latência, erros de entrada, síntese, fidelidade e gravação. |
| Leitura em nuvem | Eventos Realtime, áudio e transcrição, erros de resposta, credenciais sintéticas, cancelamento, tempo esgotado, modelos, isolamento entre provedores e ausência de segredos nas mensagens. |
| Leitura local | Conversão de amostras e destaque com ou sem marcadores. Na suíte completa, Luciana e Joana produziram áudio não silencioso em memória no Mac de teste. |
| Segurança | Bloqueio de chave no texto, prazo de leitura do descritor, resposta acima do limite, MP3 incompleto, pasta redirecionada, permissões compartilhadas e ACLs em pastas sintéticas. |
| Avisos locais | Entradas sintéticas dos dois agentes, descarte de conteúdo privado, socket temporário com ouvinte único, prioridade, agrupamento, deduplicação, pausa para leitura manual e WAV privado sob demanda. |

**Experiência real relatada pelo usuário.** A OpenAI Realtime reproduziu fielmente uma frase curta em um teste anterior ao salvamento. O usuário também confirmou na versão 1.3.0 que uma leitura local gerou um WAV e que o Finder o abriu corretamente. A ElevenLabs leu com sucesso um trecho curto em um teste real relatado pelo usuário. Leituras longas na ElevenLabs seguem pendentes de validação real.

## Estrutura e desenvolvimento

- `Sources/` contém a interface, controle de reprodução, síntese, validação, conversão e gravação de áudio.
- `CLI/` contém a linha de comando e reutiliza os provedores, a síntese local e a gravação da interface.
- `Tests/` contém os cenários automatizados e as amostras construídas em memória.
- `Resources/Info.plist` define nome, versão, metadados do pacote e finalidade do acesso a Documentos.
- `scripts/` contém os comandos de compilação e testes e a geração do ícone.

O Git ignora os pacotes compilados, as pastas de compilação, arquivos de áudio e vários formatos comuns de dados privados. Revise o conteúdo de cada alteração antes de preparar um commit. Nunca inclua gravações pessoais ou chaves no repositório.
