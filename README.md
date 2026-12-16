# Sky Voice

O Sky Voice lê em voz alta o texto que você digita ou cola. O aplicativo é nativo do macOS, feito em Swift com AppKit e AVFoundation. O modo local funciona sem conta ou conexão de rede.

| Modo | Onde o texto é processado | Como iniciar |
| --- | --- | --- |
| **Neste Mac** (padrão) | No próprio Mac, sem chave | **Ler** ou ⌘↩ |
| **API da OpenAI** | Na OpenAI, com possível cobrança | **Ler com OpenAI** |
| **ElevenLabs** | Na ElevenLabs, com consumo de créditos | **Ler com ElevenLabs** |

## Compilar a versão 1.2.1

Para compilar a partir dos fontes de `olimposlabs/sky-voice`, use um Mac com macOS 14 ou posterior e as ferramentas de linha de comando da Apple. O projeto usa os frameworks do sistema e dispensa pacotes externos. Na raiz do projeto, execute

```sh
./scripts/build.sh
```

O script gera o ícone, compila para a arquitetura do Mac, cria **Sky Voice.app** na raiz e verifica a assinatura ad hoc. O pacote é para uso local, sem certificado de distribuição ou notarização. A compilação não abre o app.

## Ouvir um texto neste Mac

1. Abra **Sky Voice.app** com um clique duplo. A janela abre vazia, no modo **Neste Mac**.
2. Clique no editor e use **⌘V**, ou use **Colar**. O texto entra na posição do cursor e substitui a seleção, se houver. Para substituir tudo, selecione o conteúdo com **⌘A** antes de colar.
3. Escolha a voz em português e ajuste a velocidade de **0,50× a 2,00×**. Clique no valor para voltar a **1,00×**.
4. Clique em **Ler**. **Pausar** muda para **Retomar** durante a pausa. **Parar** encerra a leitura. Uma nova leitura começa do início.

O app destaca a palavra indicada pelo macOS. Para editar o texto, trocar de voz ou mudar a velocidade durante a leitura, primeiro clique em **Parar**. O botão **Limpar** apaga o texto do editor. Fechar a janela encerra o app e descarta a sessão.

| Atalho | Ação |
| --- | --- |
| ⌘V | Colar no campo em foco |
| ⌘↩ | Ler, somente no modo Neste Mac |
| ⌘P | Pausar ou retomar |
| ⌘. | Parar |
| ⌘Z | Desfazer uma edição do texto |
| ⌘W ou ⌘Q | Encerrar a sessão |

### Escolha da voz local

A lista mostra vozes instaladas da Apple em português, excluindo vozes pessoais e de extensões de terceiros. O app prioriza vozes comuns do Brasil, dá preferência às versões Premium e Aprimorada e favorece Luciana em caso de empate. Se não houver uma voz em português disponível, a leitura local fica desativada. O app não baixa vozes.

A qualidade depende das vozes do Mac. Experimente **Luciana** para português brasileiro ou **Joana** para português europeu. A velocidade percebida varia com a voz. Uma voz local pode soar mais mecânica que as vozes do ChatGPT.

## Leitura com a ElevenLabs

**Ao clicar em Ler com ElevenLabs, o texto é enviado à ElevenLabs e a síntese consome créditos da sua conta.** Confira o texto inteiro antes de começar. Selecionar o modo, a voz ou o modelo e preencher os campos não faz nenhuma chamada.

1. Selecione **ElevenLabs** e informe sua própria chave no campo protegido **Chave da API da ElevenLabs**. A chave precisa ter permissão para síntese de voz.
2. Escolha **Sarah**, **George**, **Charlotte** ou **Daniel**. Para usar uma voz específica de português brasileiro ou europeu disponível na sua conta, selecione **Outra voz por ID…** e cole apenas o identificador no campo **ID da voz**. A lista vem com o app e não consulta o catálogo da conta.
3. Escolha o modelo e ajuste a velocidade. Para a ElevenLabs, o app oferece uma faixa de **0,70× a 1,20×** e mantém esse ajuste separado dos outros modos.
4. Clique em **Ler com ElevenLabs**. Os controles **Pausar**, **Retomar** e **Parar** são os mesmos dos demais modos.

**Cuidado com o campo ID da voz.** Ele faz parte do endereço da requisição. O app desabilita a leitura se o valor for igual à chave informada ou começar com `sk_` ou `sk-`, inclusive em maiúsculas e com espaços externos. O cliente verifica novamente antes de montar o endereço. Se aparecer o aviso, substitua o valor pelo ID da voz. O botão **Apagar chave** limpa também o ID suspeito. Essa proteção não identifica todo formato possível de chave.

| Modelo | Quando usar | Português |
| --- | --- | --- |
| **Multilingual v2 · Qualidade** (padrão) | Narração e textos longos | Reconhece o idioma pelo texto. Em frases muito curtas, a detecção pode variar. |
| **Flash v2.5 · Rapidez** | Quando a prioridade é começar a ouvir mais cedo | O app solicita português com `language_code` igual a `pt`. |

O sotaque depende da voz e do modelo. As quatro vozes incluídas são sugestões multilíngues, sem garantia de sotaque nativo. A conta pode ter restrições de acesso. Se a voz não estiver disponível, escolha outra ou confira o ID. O app usa `POST https://api.elevenlabs.io/v1/text-to-speech/{voice_id}` com autenticação no cabeçalho `xi-api-key`, modelo `eleven_multilingual_v2` ou `eleven_flash_v2_5` e formato `mp3_44100_128`.

## Leitura com a OpenAI

**Ao clicar em Ler com OpenAI, o texto é enviado à OpenAI e o uso da API pode gerar custos.** Escolha **Neste Mac** para manter a síntese local.

1. Selecione **API da OpenAI**. Confira o texto inteiro, inclusive eventuais dados sensíveis. A leitura sempre considera o conteúdo completo do editor.
2. Informe sua própria chave no campo protegido da janela. Nunca a cole no corpo do texto.
3. Escolha uma voz, por exemplo **Marin** ou **Cedar**, e a velocidade desejada. Clique em **Ler com OpenAI** para iniciar. Selecionar o modo, informar a chave ou colar texto não inicia o envio.

Desde a versão 1.2, o Sky Voice usa o modelo [gpt-realtime-2.1-mini](https://developers.openai.com/api/docs/models/gpt-realtime-2.1-mini) pela Realtime API. O [guia de síntese da OpenAI](https://developers.openai.com/api/docs/guides/text-to-speech) anuncia a desativação de `gpt-4o-mini-tts` em **6 de janeiro de 2027**. O app já dispensou o antigo endpoint `/v1/audio/speech`. A conta precisa ter acesso ao novo modelo.

### Como a leitura é conferida

O app envia o texto separado das instruções de narração em português brasileiro. O modelo recebe a orientação de ler também perguntas e comandos como texto, sem respondê-los. O Sky Voice aguarda a conclusão do trecho e compara a transcrição enviada pelo próprio modelo com o original antes de tocar o áudio.

- A comparação considera a ordem das palavras, os acentos, as repetições, as negações e os números. Ela tolera diferenças de maiúsculas, espaços e pontuação comum.
- Se a transcrição faltar ou divergir, ou se a resposta vier incompleta, o app interrompe a leitura. O trecho afetado não toca e os seguintes não são enviados. O serviço ainda pode cobrar pelo trecho processado.
- **A voz é gerada por IA e pode alterar palavras ou pronúncias.** Conferir a transcrição não verifica diretamente o som. Símbolos e pontuação podem passar despercebidos. Uma leitura correta também pode ser bloqueada se a transcrição escrever “dez” no lugar de “10”. Para prosseguir sem novo envio, selecione **Neste Mac** e clique em **Ler**.

Cada trecho usa uma [conexão WebSocket](https://developers.openai.com/api/docs/guides/voice-websockets?api=realtime) independente em `wss://api.openai.com/v1/realtime?model=gpt-realtime-2.1-mini`. O app pede uma resposta de áudio sem histórico ou ferramentas, sem ativar o microfone. Ele reúne [os eventos de áudio e transcrição](https://developers.openai.com/api/docs/guides/realtime-conversations#working-with-audio-output-from-a-websocket) em memória, exige `response.done` com estado `completed` e monta um WAV PCM de 16 bits, mono, a 24 kHz. A velocidade de **0,50× a 2,00×** é aplicada no Mac. O limite de espera é de 120 segundos por trecho.

## Chaves, privacidade e custos dos dois serviços

- **Para apagar a chave**, pare a leitura e clique em **Apagar chave**. Trocar de modo, inclusive diretamente entre ElevenLabs e OpenAI, ou fechar o app também descarta a chave. Cada serviço exige sua própria chave.
- A chave permanece na memória da sessão e autentica cada pedido ao serviço escolhido. O app não a grava em arquivos, preferências, Chaves do macOS ou logs. Também não salva histórico de texto ou arquivos de áudio. A área de transferência do macOS é independente do app. Cole a chave somente no campo protegido.
- A conexão usa uma sessão efêmera, sem cache de respostas, cookies ou armazenamento de credenciais. O cliente recusa redirecionamentos. Ele não mostra o conteúdo bruto de erros do servidor.
- Textos longos são divididos preferencialmente no fim de frases ou em quebras de linha. O app usa até **720 bytes UTF-8 na OpenAI** para limitar o tamanho de cada narração conferida e **1.800 bytes UTF-8 na ElevenLabs**. Cada trecho fica destacado durante a geração e a reprodução. Podem ocorrer pausas entre trechos.
- Cada trecho gera um pedido. **Pausar** impede o início do próximo trecho. Se já houver um pedido em andamento, ele pode terminar e o áudio aguardará **Retomar**. **Parar** cancela a tarefa em andamento e evita novos pedidos. O serviço pode cobrar ou descontar créditos por pedidos já recebidos. Reiniciar a leitura envia o texto novamente.
- Se houver falha, a leitura para e a janela informa o problema. Confira a chave, as permissões, o modelo e o saldo quando aplicável. Se o limite de pedidos for atingido, aguarde antes de tentar novamente. O app não tenta outro serviço nem repete o pedido automaticamente.

## Testes realizados

Verificações realizadas em Apple Silicon com Swift 6.3.3, sem chamadas de rede ou credenciais reais.

| Verificação | Resultado |
| --- | --- |
| Compilação do pacote | Executável arm64, `Info.plist` válido, apenas bibliotecas do sistema e assinatura local verificada por `codesign`. |
| Síntese local real | Luciana (Brasil) e Joana (Portugal) concluíram a frase de demonstração com sinal de áudio não silencioso em memória. A lista de vozes varia conforme o Mac. |
| Velocidade e lista de vozes | Validadas as velocidades mínima, normal e máxima, identificadores sem duplicação e rejeição de voz inexistente. |
| OpenAI Realtime com WebSocket simulado | Validados endereço, cabeçalhos com marcador inválido, evento de criação, separação do texto e das instruções, voz, recepção de vários blocos de áudio e encerramento. Testados erros, interrupções, tempo esgotado e cancelamento. |
| Fidelidade e áudio da OpenAI | Verificados transcrição ausente ou alterada, troca de números, comandos, perguntas, identificadores inconsistentes e respostas incompletas. Uma divergência impediu a reprodução e o envio do trecho seguinte. O AudioToolbox abriu um WAV sintético em memória e confirmou formato e amostras. |
| Cliente da ElevenLabs com transporte simulado | Validados destino, cabeçalhos, modelos, idioma, formato, velocidade, ID de voz, limite de bytes, chave inválida, falta de créditos, permissões, limite de pedidos, erros HTTP, áudio inválido e cancelamento. |
| Formulário ElevenLabs em memória | Os controles do AppKit bloquearam um ID sintético com prefixo de chave, inclusive com outra chave no campo protegido. Forçar a ação e chamar o controlador diretamente geraram zero pedidos. Um ID válido gerou um pedido e uma reprodução simulados. |
| Controles com reprodutores simulados | Verificados pausa, retomada, parada, destaque, erro de reprodução e pausa durante a geração ou na troca de trecho. Uma resposta atrasada da ElevenLabs após parar foi descartada durante uma leitura da OpenAI. |
| Isolamento dos serviços | Conferidos os destinos e os cabeçalhos de cada cliente com marcadores distintos. Os erros simulados não expuseram a chave nem o texto. O transporte de rede real fica fora do executável dos testes. |
| Divisão de texto | Verificados espaços, acentos, emojis, índices UTF-16, limites e textos longos. |

A frase usada foi “Olá! Esta é uma demonstração de leitura em português.” A síntese local escreveu em buffers de memória, sem saída nos alto-falantes.

**Limites da verificação.** O teste do formulário usou os controles reais em memória, sem abrir uma janela ou acessar a área de transferência. O app não foi iniciado e nenhuma tela foi capturada. A aparência, o uso interativo da janela, o som nos alto-falantes e a naturalidade das vozes não foram avaliados. Os testes não acessaram os serviços externos.

### O que falta validar com a OpenAI

Um teste real requer autorização para enviar texto e gerar custos, conexão que permita WebSocket seguro, uma chave pessoal informada apenas na janela e um projeto com acesso ao modelo e saldo disponível. Comece com uma frase curta sem dados pessoais. Confira se a conexão é aceita, se a voz lê perguntas em vez de respondê-las e se o áudio corresponde ao texto. Depois verifique números, nomes próprios, várias frases, pausa, retomada e parada entre trechos. Compare o tempo de espera e o consumo registrado na conta. A conta e a cobrança da ElevenLabs também não foram testadas.

## Executar os testes

Na raiz do projeto, execute a suíte completa com uma voz da Apple em português disponível no Mac.

```sh
./scripts/test.sh
```

Para dispensar a síntese local, use `./scripts/test.sh --mocks`. Os dois modos exercitam os controles do AppKit em memória e simulam os serviços externos. Nenhum deles abre a janela, exige chaves ou envia texto às APIs.

Os fontes ficam em `Sources/`, os testes em `Tests/` e os metadados em `Resources/Info.plist`. A compilação usa `scripts/Icon.swift` e `iconutil` para gerar o ícone em `.build/`. O Git ignora essa pasta e o pacote compilado.
