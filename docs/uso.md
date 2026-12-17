# Guia do LoungeTalk

Salas privadas de voz para até **oito pessoas**, incluindo quem hospeda. Uma pessoa abre o Lounge e participa da conversa no próprio aparelho. Quando ela encerra a sala, a sessão acaba para todos.

Sem cadastro, histórico, anúncios, servidor central ou telemetria do app. A interface acompanha o idioma do sistema e permite trocar entre português, inglês, espanhol, italiano, francês, alemão e neerlandês. Se o sistema usar outro idioma, a interface inicia em inglês.

![Tela de criação de uma sala no LoungeTalk](imagens/inicio.png)

O menu **Aparência** fica ao lado da engrenagem. A tela inicia de acordo com a preferência clara ou escura do sistema. Você pode mudar para [Claro](imagens/inicio.png), [Escuro](imagens/escuro.png) ou [OLED](imagens/oled.png). No OLED, o fundo e o painel são pretos. A escolha dura até fechar o aplicativo.

## Instalação

Baixe o pacote para o seu sistema em [Releases](https://github.com/danielescada/LoungeTalk/releases). O código-fonte e as [instruções de compilação](desenvolvimento.md) também estão disponíveis.

- **Linux x86_64** — dê permissão de execução ao AppImage nas propriedades do arquivo e abra-o. Se o sistema não permitir a montagem por FUSE, execute `./LoungeTalk-0.0.1-Linux-x86_64.AppImage --appimage-extract-and-run` na pasta do download.
- **Android 7 ou posterior** — abra o APK universal no aparelho. Se você usou um APK de desenvolvimento com outra assinatura, desinstale a cópia antiga antes de instalar a primeira versão pública.

A versão inicial oferece pacotes para Linux e Android. Os projetos de Windows, macOS e iOS estão em desenvolvimento. A câmera e o áudio em aparelhos móveis ainda precisam de testes físicos.

## Primeira conversa

1. Em **Criar Lounge**, escolha o nome e a senha. Os botões de dado geram 32 caracteres aleatórios por campo, incluindo letras maiúsculas, minúsculas e números. Se preferir digitar, use uma senha longa e exclusiva, com pelo menos oito caracteres. **Guarde a senha antes de abrir a sala.** A senha gerada pode ser copiada explicitamente no formulário. O app não a mostra de novo dentro da sala.
2. Escolha um apelido ou deixe o campo vazio para receber um nome temporário. **Começar no mudo** permite entrar só para ouvir. Clique em **Abrir Lounge**.
3. Em **Convidar**, escolha o tipo de convite. Mostre o QR Code ou copie o convite. Envie a senha por outro canal de confiança.
4. Quem recebe escolhe **Entrar** e cola o texto em **Nome ou convite do Lounge** ou toca no símbolo de QR para abrir uma imagem PNG ou JPEG ou usar a câmera no Android e no iOS. Os dois caminhos preenchem o mesmo formulário. Confira o nome e o destino, digite a senha e selecione **Entrar no Lounge**. A leitura sozinha não conecta.
5. Para sair, clique em **Sair**. O anfitrião usa **Encerrar Lounge** e confirma o encerramento para todos.

### Qual convite usar

| Escolha | Quando usar | O que o QR ou texto contém |
| --- | --- | --- |
| **Local sem IP** | Mesma rede com descoberta local permitida nos dois aparelhos | Só o nome da sala. A entrada usa broadcast IPv4. |
| **Com IP** | Internet, rede privada roteada, Wi-Fi sem descoberta ou iPhone e iPad na configuração padrão | Nome da sala, endereço e porta. Escolha um endereço da lista ou digite um IP alcançável. |

**Nenhum dos dois inclui a senha.** Quem receber a imagem consegue ler o mesmo conteúdo do texto. Cada convidado se conecta diretamente ao aparelho que hospeda o Lounge. Ambos conhecem o IP usado na conexão. O anfitrião distribui o áudio ao restante do grupo.

Recolher o campo de IP mantém o destino do convite. Se o endereço não responder, o app avisa e encerra a tentativa. Para mudar para a busca local, leia ou cole um convite **Local sem IP**. Também é possível apagar o endereço e recolher o campo antes de entrar.

No desktop, **Salvar QR em PNG** grava a imagem apenas quando você escolhe onde salvá-la.

[Exemplo de convite local](imagens/convite.png)

### Pela internet

O anfitrião precisa estar acessível por **UDP na porta 42850**. O LoungeTalk não consulta serviços de IP público, não altera o roteador, não usa servidores de retransmissão e não publica nomes de salas. Por isso, o nome da sala sozinho não indica onde ela está na internet.

- Em uma rede privada compartilhada, use o endereço do anfitrião nessa rede.
- Com IPv6 global acessível, use o endereço do anfitrião e permita a entrada UDP correspondente no firewall.
- Com IPv4 público no roteador, pode ser necessário encaminhar a porta UDP 42850 para a máquina anfitriã. O IP privado mostrado pelo app costuma atender apenas à rede local. Em **Convidar → Com IP**, digite o IP público conhecido para gerar o convite. Confira as regras do roteador e remova o encaminhamento quando deixar de usá-lo.
- Com CGNAT, o encaminhamento no roteador doméstico pode ser insuficiente. Outra pessoa com um endereço alcançável pode hospedar a sala.

Exemplo ilustrativo de convite sem senha, com endereço reservado para documentação, `lounge://192.0.2.10:42850/Noite%20de%20jogos`. Também é possível digitar o nome e expandir **Usar endereço IP**. São aceitos IPs numéricos, inclusive `[IPv6]:porta`. O app não resolve nomes DNS.

## Durante a chamada

![Sala de exemplo com quatro pessoas fictícias](imagens/sala.png)

- **Silenciar** desliga a captura do seu microfone. O anel verde indica atividade de voz estimada localmente.
- O controle de volume e o alto-falante à direita de cada participante afetam apenas o que você ouve. Ao reativar alguém, o volume anterior volta.
- Na engrenagem, escolha a entrada e a saída disponíveis, o ganho do microfone, o volume geral e a qualidade da voz que você envia. Use fones para evitar retorno. O app ainda não faz cancelamento acústico de eco.
- Em desktops com bandeja disponível, fechar a janela durante a chamada oculta o aplicativo e mantém a sala. Pelo ícone, é possível restaurar, silenciar ou **Fechar aplicativo**. Sem bandeja, fechar a janela encerra o processo. Em algumas configurações do GNOME, é preciso suporte a AppIndicator.
- No Android, uma notificação identifica a chamada em segundo plano. A plataforma e a política de bateria podem limitar a atividade em segundo plano. Mantenha o anfitrião ligado e conectado.

Todas as preferências ficam na memória do processo. A lista de participantes, os volumes individuais e as chaves pertencem à sessão. Uma nova sala começa vazia.

## O que fica privado

O áudio e os dados da sala são cifrados no transporte entre cada convidado e o anfitrião. **O anfitrião participa da chamada e recebe o áudio em claro depois da decifragem**. Ele cifra cada cópia enviada aos outros participantes. Use a sala com pessoas de confiança. Quem conhece a senha pode entrar e escolher um apelido.

O app não grava a voz nem mantém histórico de endereços, participantes ou senhas. Convites que você salva em PNG ou copia para a área de transferência ficam sob seu controle. A comunicação de rede deixa metadados visíveis, como IPs, horários e volume de tráfego. O sistema operacional, a área de transferência e gravações feitas por outras pessoas estão fora do controle do app. A implementação ainda não passou por auditoria de segurança independente. Veja o [modelo de segurança](../SECURITY.md).
