# Como usar o LoungeTalk

[Início](../../README.md) · [English](../en/guide.md)

Convites criptografados exigem a [v0.0.7](desenvolvimento.md) ou posterior nos dois aparelhos. Esta versão também lê convites antigos por QR e texto.

## Instalar

Baixe o arquivo do seu sistema na [página da versão 0.0.7](https://github.com/danielescada/LoungeTalk/releases/tag/v0.0.7).

- **Linux x86_64** — permita a execução do AppImage nas propriedades do arquivo e abra-o. Se a montagem por FUSE falhar, abra um terminal na pasta do download e execute `./LoungeTalk-0.0.7-Linux-x86_64.AppImage --appimage-extract-and-run`.
- **Android 7 ou posterior** — abra o APK universal. A versão pública anterior e esta têm a mesma assinatura. Uma cópia de desenvolvimento assinada com outra chave pode precisar ser desinstalada.

Para conferir o download, compare o SHA-256 do arquivo com o valor em `SHA256SUMS.txt` na mesma página. Também há [instruções para compilar](desenvolvimento.md) o projeto.

## Abrir a sala e convidar

1. Em **Criar Lounge**, digite o nome e a senha ou clique nos ícones de dado. Escolha um apelido se quiser.
2. Guarde a senha antes de abrir. O botão **Copiar senha** aparece quando você usa o gerador. O app não exibe a senha dentro da sala.
3. Clique em **Abrir Lounge** e depois em **Convidar**. O QR e o texto copiado contêm o mesmo convite criptografado. Use uma senha forte e exclusiva e envie-a à parte.

| Onde estão os convidados? | Opção | O que compartilhar |
| --- | --- | --- |
| Na mesma rede, com descoberta permitida | **Local sem IP** | O nome da sala ou o convite local. |
| Em outra rede, no iPhone ou no iPad | **Com IP** | O convite com um endereço do anfitrião acessível aos convidados. |
| No mesmo Wi-Fi, mas a busca falhou | **Com IP** | O convite com o IP local do anfitrião, se a rede permitir comunicação entre aparelhos. |

## Convites de uso único e bloqueio

Em **Convidar**, escolha o endereço e ative **Convite de uso único**. Compartilhe em privado o QR ou o texto completo, inclusive o trecho após `#`. Quem tiver uma cópia poderá ver o destino. Ambos valem para a mesma entrada por até dez minutos. Quem recebe confere o destino e entra sem a senha da sala. Se você editar o destino ou o nome, precisará colar ou ler o convite de novo.

Para convidar outra pessoa, gere outro convite. Fechar o painel mantém a validade dos convites emitidos. Há um limite de oito pendentes. O cadeado na sala impede novas entradas e cancela todos os convites de uso único pendentes. Ao destrancar, a senha original volta a permitir entradas. A reconexão de quem já entrou continua disponível.

## Entrar

Selecione **Entrar**. Cole o convite no campo do nome ou toque no leitor de QR. Você pode abrir uma imagem PNG ou JPEG ou usar a câmera no celular. Para abrir um convite comum criptografado, digite a senha da sala e selecione **Abrir convite**. Em caso de erro, o app interrompe a operação antes de acessar a rede. Confira a senha e o convite e tente novamente.

Convites de uso único abrem na hora. Confira a sala e, se o convite for direto, expanda **Endereço IP** para verificar o endereço e a porta. A conexão só começa ao selecionar **Entrar no Lounge**. Na rede local, você ainda pode digitar o nome e a senha da sala diretamente.

<img src="../screenshots/pt-BR/mobile.png" width="280" alt="Sala em tela estreita com controles de volume e microfone">

## Durante a conversa

- **Silenciar** desliga o seu microfone. **Silenciar para mim** e o volume ao lado de cada pessoa afetam apenas o que você ouve.
- Na engrenagem, selecione o microfone, a saída, os volumes e a qualidade da voz. Comece com **Equilibrada**. Se a conexão oscilar, experimente **Auto**. A taxa da sua voz alterna entre 16 e 24 kb/s. Ao silenciar alguém ou pausar a escuta, seu app pede ao anfitrião que interrompa esses envios para você. Fones ajudam a reduzir o eco.
- No desktop com bandeja disponível, fechar a janela mantém a sala ativa. Sem bandeja, fechar a janela encerra o app. No Android, uma notificação indica a chamada em segundo plano.
- **Sair** desconecta você. Se você hospeda, **Encerrar Lounge** encerra a conversa para todos.

## Controles de voz

Antes de entrar, abra as configurações e escolha **Testar microfone**. Fale por dois segundos. O app reproduz a amostra localmente e descarta o áudio. O teste usa os dispositivos e volumes exibidos.

Com o microfone desligado, segure o botão de voz para falar. Solte para voltar ao mudo. Cada pressão dura até 60 segundos. O botão de fones desliga a escuta e o microfone. Ao voltar a ouvir, o microfone continua desligado. O ícone da bandeja indica o estado da chamada.

No desktop, ative **Atalhos globais** nas configurações. F8 permite falar enquanto pressionada, F9 alterna o microfone e F10 alterna a escuta. As teclas só são registradas durante a chamada. No Wayland, confirme os atalhos no portal do sistema. Se o registro falhar, o app avisa e os atalhos ficam disponíveis na janela.

## Reconexão

Se a conexão cair, mantenha o app aberto. Ele tenta o mesmo anfitrião por até 30 segundos. Seu microfone mantém o estado anterior quando o áudio volta. Você pode silenciar ou sair durante a espera. Se o anfitrião encerrar a sala ou mudar de endereço, peça um novo convite.

## Quando a conexão falhar

**Na rede local**, confira as permissões e tente o IP local. Redes de visitantes podem isolar os aparelhos.

**Pela internet**, o anfitrião precisa receber UDP na porta 42850. Use um IPv6 global alcançável ou um IPv4 público com o encaminhamento necessário no roteador. O endereço privado exibido no app geralmente só funciona na rede local. O LoungeTalk não consulta serviços externos para descobrir seu IP público nem abre o roteador automaticamente.

Se a operadora usar CGNAT e não houver um endereço acessível, outra pessoa pode hospedar. Se o endereço mudar, gere um novo convite.

[Segurança e privacidade](../../SECURITY.md) · [Funcionamento da rede e do áudio](arquitetura.md)
