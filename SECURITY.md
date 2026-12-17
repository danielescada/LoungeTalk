# Segurança e privacidade

Esta é uma versão inicial para grupos de confiança. O código e os testes estão disponíveis para revisão. Não houve auditoria independente da integração criptográfica nem validação sob tráfego hostil na internet.

## Limites de confiança

O anfitrião é um dos participantes. Cada convidado estabelece um canal autenticado e cifrado com ele. O anfitrião vê o endereço de rede de cada convidado, pode ouvir todas as vozes e controla a distribuição dos pacotes. Um anfitrião modificado pode alterar a lista ou o áudio retransmitido. A cifragem não protege um convidado contra o próprio anfitrião.

A senha é compartilhada. Ela autentica o acesso à sala e não comprova a identidade civil ou o apelido de ninguém. Alguém com a senha pode abrir uma sala de mesmo nome e senha. Compartilhe o convite e a senha apenas com quem deve participar. Use senhas longas, únicas e imprevisíveis. Se a senha vazar, encerre a sala e crie outra com senha diferente.

## Proteções do protocolo

- O app usa [dsrp](https://pub.dev/packages/dsrp) para SRP-6a com SHA-256 e parâmetros locais fixos do grupo de 3.072 bits do [apêndice A da RFC 5054](https://www.rfc-editor.org/rfc/rfc5054#appendix-A). O cliente e o anfitrião não aceitam grupo, gerador ou parâmetros de custo enviados pela outra ponta. O protocolo do LoungeTalk não é TLS-SRP.
- O nome do Lounge entra na identidade de autenticação. A derivação usa [Argon2id](https://www.rfc-editor.org/rfc/rfc9106) com 19.456 KiB, duas iterações, paralelismo 1 e sal de 32 bytes por sala. As provas são verificadas nos dois sentidos. Nomes, senha e apelidos não são enviados nos pedidos de descoberta ou autenticação.
- A chave da sessão alimenta [HKDF-SHA-256](https://www.rfc-editor.org/rfc/rfc5869) com identificadores de direção diferentes. Os registros de áudio e controle usam [ChaCha20-Poly1305](https://www.rfc-editor.org/rfc/rfc8439) do pacote [cryptography](https://pub.dev/packages/cryptography). Há contadores monotônicos por chave e uma janela de 63 posições contra repetições. Uma etiqueta inválida não avança a janela.
- O anfitrião usa o canal autenticado para determinar quem enviou a voz. Não confia no ID sugerido pelo convidado. O tamanho dos pacotes, a fila de áudio, o número de admissões e os pedidos pendentes têm limites. Esses limites não impedem saturação da rede ou negação de serviço.
- As [especificações do protocolo](docs/arquitetura.md) e os [testes](app/test/) descrevem a implementação. Entre os testes há alteração de bytes, repetição, senha incorreta e inspeção dos pacotes de uma sessão sintética. O resultado desses testes não equivale a uma prova de segurança.

## O que alguém na rede pode observar

A descoberta local envia um pedido genérico por broadcast, inclusive a dispositivos que não estão na sala. Esses dispositivos podem inferir o uso do LoungeTalk. Existe uma alternativa direta por convite com IP ou endereço digitado. Com ela o app não faz a busca por broadcast.

Endereços IP, horários, volume de dados, duração aproximada, versão, informações públicas do acordo de chave e padrões de fala podem ser observáveis. Não há anonimização, preenchimento integral do tráfego nem ocultação de atividade de voz. Não há diretório global, STUN, TURN, consulta externa de IP ou busca DNS no fluxo de chamada.

### QR Codes e dados de acesso

O convite local usa `lounge://local/Nome` e omite o endereço. O convite direto usa `lounge://IP:porta/Nome` e expõe o IP a qualquer leitor da imagem ou texto. A senha nunca é incorporada ao QR. O QR é uma representação do convite, sem autenticação própria. Confira a origem antes de entrar. O leitor aceita os formatos do LoungeTalk, ignora links arbitrários e só preenche o formulário. Ele não inicia uma chamada nem abre um navegador.

Durante a conexão, cada convidado e o anfitrião conhecem o endereço de rede usado entre eles. Um QR não torna o tráfego anônimo. Serviços que encaminham tráfego poderiam mudar quem vê o IP, mas exigiriam infraestrutura adicional. O app mantém o modelo direto. Para contexto sobre exposição de endereços em conexões diretas, consulte a [RFC 8828](https://www.rfc-editor.org/rfc/rfc8828.html#section-3).

Cada botão de dado gera uma cadeia de 32 caracteres com o gerador criptográfico do sistema, por meio de `Random.secure()`. O app não copia a senha automaticamente. **Copiar senha** e **Copiar convite** são ações distintas. A área de transferência pode ter histórico ou sincronização. O arquivo PNG salvo por decisão do usuário permanece até ser removido por ele.

O leitor de QR processa imagens localmente. Abrir uma imagem permite ao seletor do sistema acessar apenas o arquivo escolhido. Em celulares o seletor pode importar uma cópia temporária. O app tenta liberar as cópias reconhecidas em seu cache privado. A câmera funciona somente a pedido, sem captura de áudio e sem gravação de vídeo. Ao sair do leitor ou colocar o app em segundo plano, ele libera a câmera. Um provedor de arquivos em nuvem escolhido pelo usuário tem sua própria política de acesso.

## Retenção

O app não mantém cadastro, banco de dados, cache de chamadas, gravação, histórico de endereços, relatório remoto de falhas ou telemetria própria. Ao sair, a sessão fecha sockets, cancela temporizadores, libera dispositivos e codecs, descarta participantes e encerra o isolate. Os buffers sob controle da implementação para o verificador e as chaves direcionais são invalidados ao encerrar a sessão.

A linguagem gerenciada pode manter cópias temporárias de strings, valores de autenticação e amostras até a coleta de lixo. Não há garantia de apagamento forense de RAM, swap, despejos de falha, teclados, miniaturas do sistema ou dados que outros aplicativos e participantes decidam registrar. O app não apaga regras criadas manualmente no firewall ou no roteador. Ferramentas de desenvolvimento e serviços do sistema operam sob políticas próprias.

## Comunicação de falhas

Ao compartilhar este projeto em um repositório, habilite um canal privado de relatos de segurança. Inclua versão, sistema, impacto e uma reprodução com dados fictícios. Evite publicar senhas, convites reais, endereços privados, gravações ou capturas de tráfego de terceiros. O projeto ainda não tem endereço público de suporte configurado.
