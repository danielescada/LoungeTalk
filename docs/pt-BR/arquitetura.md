# Como funciona o LoungeTalk

[Início](../../README.md) · [English](../en/architecture.md)

## Responsabilidades

| Área | Arquivos | Função |
| --- | --- | --- |
| Interface | [main.dart](../../app/lib/main.dart), [ui](../../app/lib/src/ui), [strings.dart](../../app/lib/src/strings.dart) | Navegação, acessibilidade, idiomas e controles Material. |
| Ciclo da sessão | [session.dart](../../app/lib/src/session.dart), [desktop.dart](../../app/lib/src/desktop.dart) | Permissões, execução em isolate, desligamento e bandeja. |
| Rede | [address.dart](../../app/lib/src/network/address.dart), [lounge.dart](../../app/lib/src/network/lounge.dart) | Convites, sockets UDP, participantes, controle e distribuição de voz. |
| Convites | [invite.dart](../../app/lib/src/network/invite.dart), [qr.dart](../../app/lib/src/ui/qr.dart), [reader.dart](../../app/lib/src/ui/reader.dart) | Sorteio local, validação de convites, leitura e apresentação do QR. |
| Proteção | [secure.dart](../../app/lib/src/network/secure.dart) | Autenticação, derivação de chaves, criptografia e rejeição de repetições. |
| Áudio | [voice.dart](../../app/lib/src/audio/voice.dart), [native.dart](../../app/lib/src/audio/native.dart), [audio.c](../../app/native/audio.c) | Captura, codec, fila de reprodução e mistura local. |

A interface e a lógica de rede e de áudio são compartilhadas em Dart. Uma ponte C liga o Dart ao miniaudio e ao Opus. Os projetos dos sistemas operacionais contêm os inicializadores do Flutter e pequenas integrações específicas, como o serviço de chamada do Android e a solicitação do microfone no macOS.

Cada chamada usa um isolate próprio. Ele controla os sockets, a autenticação, os dispositivos e os codecs. A interface envia comandos e recebe alterações na lista de participantes, no mudo e na atividade de voz. Amostras de áudio não atravessam a interface. Ao ficar na bandeja, a janela se desvincula da atualização da lista.

## Convites e geração de credenciais

O QR codifica exatamente o texto copiado. A leitura de imagem, a câmera e a colagem usam `InviteInput.parse`. O convite comum é aberto localmente após digitar a senha e selecionar **Abrir convite**. O de uso único abre na hora. A conexão só começa ao selecionar **Entrar no Lounge**. O app continua lendo convites antigos com IP ou com a palavra reservada `local`, que seleciona a busca na rede local.

### Convites criptografados (0.0.7)

O conteúdo usa UTF-8 com campos separados por quebras de linha. O primeiro campo é `local` ou um endereço numérico com porta. O segundo é o nome da sala. Somente os convites de uso único incluem a credencial de entrada no terceiro campo. Nenhum campo admite quebras de linha. O texto usa base64url sem preenchimento e tem limite de 450 caracteres.

- `lounge://p1/` antecede o sal e o conteúdo cifrado, codificados juntos. Uma vez por sala, o anfitrião deriva uma chave de 32 bytes a partir da senha em UTF-8 e de um sal aleatório independente de 16 bytes usando Argon2id (19 MiB, duas iterações e paralelismo um). O prefixo é dado associado do Argon2. A derivação usa um isolate separado. A sessão descarta a chave ao encerrar.
- `lounge://t1/` antecede o conteúdo cifrado e codificado. O fragmento após `#` leva uma chave aleatória independente de 32 bytes. O convite completo permite ler o destino mesmo após a revogação da entrada.

Ambos usam XChaCha20-Poly1305 com o prefixo exato como dado associado. O conteúdo cifrado reúne um nonce novo de 24 bytes, o texto cifrado e a etiqueta de 16 bytes. O app valida os campos autenticados antes de aceitar o destino. Convites inválidos nunca disparam a busca local. O protocolo UDP permanece igual. Veja os [testes de interoperabilidade e QR](../../app/test/invite_test.dart).

### Destino e leitura do QR

O endereço é validado antes de qualquer normalização de URI. A ausência de porta indica UDP 42850. Uma porta vazia, zero ou maior que 65535 invalida o convite. O nome é decodificado uma única vez. Recolher o editor de IP preserva o destino. Com um endereço explícito, o cliente aceita respostas apenas do IP e da porta indicados. Se o anfitrião não responder, a tentativa termina sem busca local automática, diretório distribuído ou retransmissor externo.

A matriz QR tem margem branca de quatro módulos independentemente do tema. A leitura é feita em Dart com ZXing. As imagens importadas têm limites de 12 MiB, 24 megapixels e 12.000 pixels por eixo. O leitor reduz a maior dimensão para até 1.600 pixels antes de procurar um QR. Na câmera, usa a luminância Y ou os bytes BGRA. Processa no máximo um quadro de cada vez, com intervalo mínimo de 230 ms entre tentativas. O seletor permite exportação explícita em PNG nos três sistemas de desktop.

Os dois geradores usam o mesmo alfabeto de 62 caracteres. Cada amostra usa `Random.secure().nextInt(62)`. Uma cadeia sem número, sem minúscula ou sem maiúscula é descartada por inteiro e gerada novamente. A geração de um campo não modifica o outro.

## Rede em estrela

Cada convidado envia um fluxo ao anfitrião. O anfitrião decifra os pacotes, verifica o remetente pelo canal autenticado, ajusta o identificador e cifra uma cópia para cada outro participante. Não há uma segunda compressão. O próprio anfitrião também recebe e ouve os fluxos.

```text
B ── canal B ↔ A ── A, anfitrião ── canal A ↔ C ── C
                         │
                    canal A ↔ D
                         │
                         D
```

Isso concentra o custo de envio em quem hospeda. Com N pessoas, uma fala do anfitrião gera N−1 transmissões. Uma fala de um convidado gera um envio até o anfitrião e N−2 envios a partir dele. Se todos falarem juntos, o anfitrião pode transmitir até (N−1)² cópias por intervalo. O limite atual é de oito pessoas.

## Protocolo de aplicação v1

<details>
<summary>Ver a negociação de chaves e os formatos de pacote</summary>

O formato é específico do LoungeTalk. Não há compatibilidade com clientes Discord, Mumble ou TeamSpeak. Os inteiros de vários bytes usam a ordem de rede. O receptor descarta datagramas com mais de 1.200 bytes e prefixos desconhecidos.

1. Ao hospedar, o app abre UDP 42850 em IPv4 e IPv6 quando disponíveis. Calcula o verificador da sala com um sal novo. O convidado usa uma porta local efêmera.
2. O cabeçalho inicial contém `LT`, versão 1, tipo e 12 bytes aleatórios do convidado. A solicitação de descoberta usa preenchimento até 432 bytes para que a resposta seja no máximo do mesmo tamanho. O destino é o IP do convite ou o broadcast IPv4 local quando o convidado informou só o nome.
3. O anfitrião responde com o sal de 32 bytes e o valor público B. O convidado usa nome e senha para calcular a prova M1 e o valor público A. O anfitrião verifica M1 e responde com M2 ou recusa. O convidado verifica M2 antes de enviar o apelido. A busca anônima considera até quatro ofertas por tentativa. Se houver vários Lounges, o convite direto elimina a ambiguidade.
4. O anfitrião guarda por até cerca de 15 segundos as respostas a pedidos repetidos. O convidado repete a solicitação a cada 300 ms e a prova a cada 500 ms em caso de perda. A abertura não depende da entrega de um único datagrama.
5. Registros cifrados têm prefixo `LT`, versão 1 e tipo 6, seguidos de sequência de 8 bytes, conteúdo cifrado e etiqueta de 16 bytes. Cada direção começa na sequência 1. O nonce de 12 bytes usa quatro zeros seguidos da sequência. Esta faz parte da operação autenticada. Os controles são processados em ordem crescente. A voz permite reordenação dentro da janela de recepção.
6. A cada dois segundos o convidado atualiza seu estado. O anfitrião responde com a lista completa e a distribui sempre que algo muda. Isso corrige a perda de um aviso de mudo ou saída. Desde a 0.0.4, a falta de controle válido por cinco segundos marca a conexão como instável na próxima verificação periódica. A sessão expira após 30 segundos sem controle válido. Tentativas incompletas sem participante expiram em dez segundos.
7. Ao sair, o app tenta enviar três avisos cifrados de encerramento. O tempo limite cobre o fechamento abrupto e a perda de todos os avisos. A sala não migra para outro participante.

| Tipo externo | Dados públicos de negociação |
| --- | --- |
| 1 | Pedido com identificador aleatório e preenchimento |
| 2 | Sal e B |
| 3 | M1 e A |
| 4 | M2 |
| 5 | Recusa genérica |
| 6 | Conteúdo cifrado |
| 7 | Verificação cifrada de mudança de rota |
| 8 | Pedido de uso único com seletor de 16 caracteres |
| 9–10 | Avisos de bloqueio e convite indisponível |

| Tipo interno cifrado | Dados depois do tipo de 1 byte |
| --- | --- |
| 1 | Estado do microfone em 1 byte e apelido UTF-8 |
| 2 | ID do destinatário em 2 bytes e registros de participantes com ID, mudo, comprimento e apelido |
| 3 | ID do emissor em 2 bytes, índice de quadro em 4 bytes e até 256 bytes de Opus |
| 4 | Saída ou encerramento |
| 5 | Sala cheia |
| 6–8 | Pedido de retomada, desafio e resposta de 16 bytes |
| 9 | Convite indisponível na admissão |
| 10 | Pausa, pedido de taxa reduzida e IDs de fluxos silenciados |

O convidado em reconexão mantém o destino original e envia apenas controles. Se a origem UDP mudar, o anfitrião verifica o pedido cifrado com as chaves ativas das conexões instáveis. O novo endereço precisa responder a um desafio aleatório cifrado em até cinco segundos. Os contadores, a janela de recepção, a vaga e o identificador permanecem os mesmos. A lista usa o segundo bit do estado de cada pessoa para indicar instabilidade. A retomada não usa a senha nem redescobre o Lounge.

Nomes de sala aceitam até 96 bytes UTF-8 e apelidos até 64. A sessão não distribui IPs dos convidados entre si. A identidade local usa ID 0 para o anfitrião. Apelidos não são verificados e podem coincidir.

</details>

## Admissão desde a 0.0.5

A credencial de uso único inclui um seletor público e um segredo aleatório de 32 caracteres. Apenas o seletor ocupa parte do preenchimento do pedido de descoberta. O segredo usa a mesma autenticação SRP do convite comum com um verificador independente. O anfitrião calcula esse verificador fora do processamento de áudio. O primeiro estado válido com vaga disponível consome o verificador antes de atribuir um ID, sem operação assíncrona entre esses passos. A validade é verificada também na admissão. Trancar remove os verificadores temporários e negociações incompletas. O verificador da sala permanece em memória até o encerramento.

## Proteções do protocolo

- O app usa [dsrp](https://pub.dev/packages/dsrp) para SRP-6a com SHA-256 e parâmetros locais fixos do grupo de 3.072 bits do [apêndice A da RFC 5054](https://www.rfc-editor.org/rfc/rfc5054#appendix-A). O cliente e o anfitrião não aceitam grupo, gerador ou parâmetros de custo enviados pela outra ponta. O protocolo do LoungeTalk não é TLS-SRP.
- O nome do Lounge entra na identidade de autenticação. A derivação usa [Argon2id](https://www.rfc-editor.org/rfc/rfc9106) com 19.456 KiB, duas iterações, paralelismo 1 e sal de 32 bytes por sala. As provas são verificadas nos dois sentidos. Nomes, senha e apelidos não são enviados nos pedidos de descoberta ou autenticação.
- A chave da sessão alimenta [HKDF-SHA-256](https://www.rfc-editor.org/rfc/rfc5869) com identificadores de direção diferentes. Os registros de áudio e controle usam [ChaCha20-Poly1305](https://www.rfc-editor.org/rfc/rfc8439) do pacote [cryptography](https://pub.dev/packages/cryptography). Há contadores monotônicos por chave e uma janela de 63 posições contra repetições. Uma etiqueta inválida não avança a janela.
- O anfitrião usa o canal autenticado para determinar quem enviou a voz. Não confia no ID sugerido pelo convidado. O tamanho dos pacotes, a fila de áudio, o número de admissões e os pedidos pendentes têm limites. Esses limites não impedem saturação da rede ou negação de serviço.
- As [especificações do protocolo](arquitetura.md) e os [testes](../../app/test/) descrevem a implementação. Entre os testes há alteração de bytes, repetição, senha incorreta e inspeção dos pacotes de uma sessão sintética. O resultado desses testes não equivale a uma prova de segurança.

## Caminho de áudio

O miniaudio converte o dispositivo para mono, ponto flutuante, 24 kHz. O callback nativo move amostras entre o dispositivo e dois buffers circulares de produtor e consumidor únicos. A capacidade de cada buffer é de seis quadros de 20 ms. O callback não aloca, não chama Dart e não faz operações de rede.

A cada 10 ms, quando necessário, o isolate verifica os buffers. Ajusta o ganho, limita picos e usa Opus em modo de voz, complexidade 5 e taxa variável. Com uma só pessoa na sala, não codifica nem envia voz. O modo DTX permite suprimir os marcadores de silêncio de um byte. Silenciar o próprio microfone fecha a captura. Sem captura, áudio pendente ou indicadores ativos, o temporizador de áudio para e é reativado quando chega voz.

Cada pessoa tem um decodificador e uma fila local de até seis pacotes. A espera inicial varia de um a três quadros conforme os atrasos observados. A fila usa seis posições reutilizáveis. Em pequenas falhas, o decodificador tenta compensar até dois quadros ausentes. Uma pausa maior encerra a sequência e reinicia a espera. O volume individual precede a soma das vozes, o volume geral e o limitador de pico. Silenciar alguém libera o decodificador e solicita ao anfitrião que suspenda o envio dessa voz para você. O pedido é cifrado, renovado a cada dois segundos e expira após nove segundos sem atualização. O filtro local funciona mesmo com um anfitrião antigo.

O modo **Auto** inicia em 24 kb/s. A cada dois segundos, o app avalia as sequências autenticadas. Três ou mais lacunas em pelo menos 20 pacotes, com perda estimada de pelo menos 5%, ou 3,5 segundos sem controle reduzem o alvo para 16 kb/s. A recuperação exige cinco intervalos estáveis. O anfitrião indica perdas no sentido de envio do convidado na lista cifrada. Cada participante codifica a própria voz uma vez.

A captura sem ouvintes dispensa o codificador. Na bandeja, a sinalização de fala para e o temporizador de áudio pode dormir quando não há voz a transmitir ou reproduzir. Antes de retomar a codificação, o app descarta as amostras antigas. Após oito quadros consecutivos abaixo de aproximadamente −78 dBFS, a ponte nativa pula a codificação até o próximo sinal. O Opus continua tratando o ruído ambiente comum.

## Medição de banda

O [teste de banda](../../app/test/bandwidth_test.dart) processa 500 quadros de ruído pseudoaleatório com semente fixa e, em seguida, 500 quadros zerados. Ele conta os bytes produzidos pelo codec e pelo cifrador e soma 28 bytes de IPv4 e UDP por pacote. Cada etapa representa dez segundos de áudio. Os resultados abaixo são da compilação de teste em Linux x64, em quilobits por segundo por fluxo.

| Modo | Alvo do Opus | Ruído sintético | Silêncio após o ruído |
| --- | ---: | ---: | ---: |
| Econômica | 16 | 37,37 | 0,53 |
| Equilibrada | 24 | 43,00 | 0,59 |
| Alta | 40 | 58,41 | 0,72 |

Os números não representam uma chamada humana medida na internet. Não incluem controle, cabeçalhos de enlace, VPN ou perdas. Com IPv4, o custo adicional de cada pacote de voz é de 63 bytes além do Opus. A 50 pacotes por segundo, isso equivale a 25,2 kb/s. IPv6 usa mais 20 bytes de cabeçalho por pacote básico. O valor real depende da atividade de voz, do ambiente e da rede.

O teste pode ser repetido com `flutter test --no-pub --dart-define=MEASURE=true test/bandwidth_test.dart`. Não há medição de consumo garantido de CPU ou memória em computadores de jogadores.
