# Sky Voice

O Sky Voice 1.3.0 é um leitor de texto nativo para macOS. Cole ou digite uma resposta, escolha uma voz e ouça a leitura em português. Ao terminar, o app salva **um arquivo WAV por leitura**. Abra esse arquivo para ouvir novamente sem gerar áudio nem gastar créditos.

O código do Sky Voice foi gerado com **Skydive e Codex por meio de comandos de voz**. A implementação usa Swift, AppKit, AVFoundation e AudioToolbox.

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
| `./scripts/build.sh --separate` | Gera `build/Sky Voice.app`. Use para preservar a cópia da raiz enquanto ela estiver em execução. |

O script valida o `Info.plist`, gera o ícone a partir de `scripts/Icon.swift`, compila para a arquitetura atual, monta o pacote e verifica a assinatura. Não inicia o Sky Voice nem configura o início de sessão. Para passar a usar uma nova compilação, termine a leitura atual, aguarde o salvamento, encerre a versão anterior e abra o novo pacote quando for conveniente. A versão aparece em **Sky Voice → Sobre o Sky Voice**.

## Primeira leitura

1. Abra o app. Ele começa em **Neste Mac**, com o editor vazio. A área de transferência só é lida quando você pede para colar.
2. Cole com **⌘V** ou com o botão **Colar**. O conteúdo substitui a seleção ou entra na posição do cursor. Para substituir tudo, use **⌘A** no editor antes de colar.
3. Escolha a voz e ajuste a velocidade. Clique no valor para voltar a **1,00×**. Nos modos de nuvem, informe a chave apenas no campo protegido do serviço selecionado.
4. Confira o conteúdo inteiro. A leitura abrange todo o editor, mesmo quando há uma seleção. Clique no botão de leitura do modo desejado.
5. Use **Pausar** e **Retomar** para continuar da mesma posição. **Parar** interrompe a leitura e descarta os trechos acumulados. Para editar o texto ou mudar as opções, primeiro pare a leitura.
6. No fim, aguarde **Salvando áudio…**. Confira o caminho exibido no rodapé e use **Mostrar no Finder** para selecionar o arquivo.

| Atalho | Ação |
| --- | --- |
| ⌘V | Colar no campo em foco |
| ⌘↩ | Iniciar a leitura somente em Neste Mac |
| ⌘P | Pausar ou retomar |
| ⌘. | Parar |
| ⌘Z | Desfazer uma edição do texto |
| ⌘W ou ⌘Q | Fechar a janela ou encerrar a sessão |

**Limpar** apaga o texto do editor. Os WAVs concluídos continuam na pasta. Fechar durante uma leitura a interrompe. Se o áudio já terminou e o app está gravando o arquivo, o fechamento normal aguarda o resultado. Uma falha de gravação mantém a janela aberta para mostrar o erro.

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

Após a conclusão, o app monta o WAV em um arquivo temporário privado na pasta de destino e só dá o nome definitivo após concluir e sincronizar a escrita. A renomeação é exclusiva. Em caso de colisão, tenta novos identificadores, até oito tentativas. Um erro normal remove o temporário. Uma interrupção abrupta do processo ou do sistema durante a escrita pode deixar um temporário oculto.

## Vozes e serviços

### Neste Mac

As vozes são da Apple, instaladas em português. O app exclui vozes pessoais e extensões de terceiros, prioriza as vozes comuns do Brasil e favorece versões Premium e Aprimorada. Experimente **Luciana** para português brasileiro ou **Joana** para português europeu, se disponíveis. O app não baixa vozes.

A síntese prepara a leitura em memória antes de começar a tocar. Textos longos podem levar mais tempo. O destaque acompanha os marcadores fornecidos pela voz. Quando eles não estão disponíveis, a posição é estimada. Se a lista estiver vazia, verifique a disponibilidade de vozes em português nos ajustes de acessibilidade do macOS.

### API da OpenAI

**Ler com OpenAI** envia o texto à OpenAI e pode gerar custos. Escolha, por exemplo, **Marin** ou **Cedar**. A conta precisa ter acesso ao modelo [gpt-realtime-2.1-mini](https://developers.openai.com/api/docs/models/gpt-realtime-2.1-mini). Desde a versão 1.2, o Sky Voice usa a Realtime API, seguindo a [orientação de migração da OpenAI](https://developers.openai.com/api/docs/guides/text-to-speech).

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
- Escolher o provedor, colar texto, digitar a chave ou ajustar a voz não inicia o envio. A geração começa pelo botão específico de cada serviço. O atalho de iniciar leitura é exclusivo do modo local.
- Cada trecho gera um pedido. Os limites usados pelo app são 720 bytes UTF-8 para a OpenAI e 1.800 para a ElevenLabs. A divisão favorece frases e quebras de linha e preserva caracteres compostos. O app destaca o trecho atual. Pode haver pausas entre trechos.
- **Pausar** impede o próximo pedido. Um pedido em andamento pode terminar e o áudio aguarda **Retomar**. **Parar** cancela a tarefa ativa e impede novos pedidos. O serviço ainda pode cobrar pelo que recebeu, mesmo se não houver reprodução ou arquivo salvo. Não há nova tentativa automática nem troca automática de serviço.
- A chave de cada serviço fica na memória da sessão e autentica seus pedidos. Para descartá-la, pare a leitura e clique em **Apagar chave**, troque de modo ou encerre o app. Não coloque a chave no texto, no ID da voz, em arquivos do projeto ou em mensagens de suporte. A área de transferência é independente do app.
- As conexões usam sessões efêmeras, sem armazenamento de credenciais, cookies ou cache de respostas. O cliente recusa redirecionamentos e omite o conteúdo bruto de erros. O tratamento de dados recebido pelo provedor depende das condições e configurações da conta.
- O app não cria arquivos de texto ou registros de chaves. **Os WAVs são persistentes e contêm a fala.** Os arquivos são criados com permissões de leitura e escrita apenas para o proprietário (`0600`). Não há criptografia própria do app. Verifique permissões, sincronização de Documentos e backups antes de narrar dados confidenciais.

## Limitações e solução de problemas

| Situação | O que verificar |
| --- | --- |
| Ler está desabilitado | Confira o conteúdo do editor, a voz disponível, a chave do serviço e, quando aplicável, o ID da voz. |
| Interrupção por transcrição | Confira números e nomes. O aviso indica o trecho em leituras longas. A voz local evita enviar o texto novamente. |
| Falha na API | Confira conexão, acesso ao modelo, chave, limites e créditos. A OpenAI tem prazo de espera de 120 segundos por trecho. |
| Áudio não salvo | Confira o caminho mostrado, o espaço livre e a permissão de Documentos em Privacidade e Segurança. Verifique se o destino é uma pasta gravável. Corrija a causa antes de repetir a leitura, pois uma nova geração pode ter custo. |
| Áudio muito longo | Divida o texto em leituras menores. O app limita a 256 MiB o áudio local e o conjunto de trechos mantidos em memória por leitura online. Cada trecho da OpenAI admite até 24 MiB de PCM e cada MP3 da ElevenLabs até 64 MiB após decodificação. O WAV clássico precisa ter menos de 4 GiB. |
| Pausas ou pronúncia irregular | A qualidade varia entre vozes e serviços. O app não remove silêncios da síntese. O decodificador detecta quadros MP3 incompletos, mas não consegue identificar a ausência de quadros inteiros sem uma referência de duração. |

## Testes

Execute na raiz do projeto, com as mesmas ferramentas usadas para compilar.

```sh
./scripts/test.sh --mocks
./scripts/test.sh
```

A primeira opção usa dados sintéticos, incluindo PCM, WAV e MP3, transportes em memória e reprodutores simulados. A segunda acrescenta síntese local de uma frase de demonstração com vozes da Apple em português. Os testes usam pastas temporárias em `.build/`, sem usar a pasta pessoal de gravações. Não usam credenciais, não fazem chamadas às APIs e não iniciam o aplicativo. O executável de testes é compilado sem `LiveTransport.swift`.

| Área | Cobertura |
| --- | --- |
| Áudio e arquivos | Reabertura e leitura dos WAVs dos três modos com AVFoundation, comparação das amostras, MP3 mono e estéreo, ordem de trechos, remoção de ID3, nomes exclusivos, permissões, colisões, destino inválido, cancelamento e limpeza de temporários. |
| Conclusão da leitura | Um único arquivo para vários trechos. Nenhum arquivo ao parar, receber evento atrasado, falhar a reprodução ou divergir a transcrição, inclusive depois de um trecho reproduzido. |
| Interface da ElevenLabs | Controles reais do AppKit em memória. ID suspeito bloqueado no formulário e no cliente sem requisições, reprodução ou arquivo. ID válido aceito com um pedido simulado e um WAV de teste. |
| Leitura em nuvem | Eventos Realtime, áudio e transcrição, erros de resposta, credenciais sintéticas, cancelamento, tempo esgotado, modelos, isolamento entre provedores e ausência de segredos nas mensagens. |
| Leitura local | Conversão de amostras e destaque com ou sem marcadores. Na suíte completa, Luciana e Joana produziram áudio não silencioso em memória no Mac de teste. |

**Experiência real relatada pelo usuário.** Antes da adição do salvamento, um teste com OpenAI Realtime reproduziu fielmente uma frase curta e a voz foi aprovada. Esse resultado vale para a frase ouvida. Não houve novo teste com serviços reais durante a implementação do salvamento. Permanecem por validar em uso real os arquivos de leituras longas, a voz da ElevenLabs, a cobrança, as permissões de Documentos e a abertura pelo Finder.

## Estrutura e desenvolvimento

- `Sources/` contém a interface, controle de reprodução, síntese, validação, conversão e gravação de áudio.
- `Tests/` contém os cenários automatizados e as amostras construídas em memória.
- `Resources/Info.plist` define nome, versão, metadados do pacote e finalidade do acesso a Documentos.
- `scripts/` contém os comandos de compilação e testes e a geração do ícone.

O Git ignora os pacotes compilados, as pastas de compilação, arquivos de áudio e vários formatos comuns de dados privados. Revise o conteúdo de cada alteração antes de preparar um commit. Nunca inclua gravações pessoais ou chaves no repositório.
