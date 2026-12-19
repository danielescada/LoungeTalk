# LoungeTalk

**Português** · [English](README.en.md)

Converse por voz com **até oito pessoas** enquanto joga, estuda ou navega. Quem abre o Lounge hospeda a conversa no próprio aparelho. Ninguém precisa criar uma conta. Quando o anfitrião encerra a sala, a chamada termina para todos.

**[Baixar a v0.0.2](https://github.com/danielescada/LoungeTalk/releases/tag/v0.0.2)** · [Linux x86_64](https://github.com/danielescada/LoungeTalk/releases/download/v0.0.2/LoungeTalk-0.0.2-Linux-x86_64.AppImage) · [Android](https://github.com/danielescada/LoungeTalk/releases/download/v0.0.2/LoungeTalk-0.0.2-Android-universal.apk)

<picture>
  <source media="(max-width: 600px)" srcset="docs/screenshots/pt-BR/mobile.png">
  <img src="docs/screenshots/pt-BR/room.png" alt="Sala Noite de jogos com quatro participantes, um microfone desligado e volumes individuais" width="820">
</picture>

## Como conversar

1. Em **Criar Lounge**, escolha um nome e uma senha. Clique no ícone de dado para gerar 32 letras e números aleatórios. Guarde a senha e clique em **Abrir Lounge**.
2. Em **Convidar**, escolha **Local sem IP** na mesma rede ou **Com IP** pela internet. Mostre o QR ou copie o texto. Envie a senha separadamente.
3. Quem recebe escolhe **Entrar**, lê o QR ou cola o convite, confere o destino e digita a senha.

| Criar a sala | Convidar amigos |
| --- | --- |
| ![Nome, senha e apelido na tela de criação](docs/screenshots/pt-BR/start.png) | ![QR de um convite local e botão para copiar o texto](docs/screenshots/pt-BR/invite.png) |

Durante a conversa, ajuste o volume de cada voz, silencie alguém só para você ou desligue seu microfone. Há três níveis de qualidade de áudio, sete idiomas e temas claro, escuro e OLED. No desktop, você pode manter a chamada na bandeja do sistema.

## Privacidade

Cada convidado se conecta diretamente ao anfitrião por um canal cifrado. O anfitrião ouve e redistribui o áudio. Os dois lados veem o IP usado na conexão. Pela internet, o anfitrião precisa receber tráfego **UDP na porta 42850**.

O app não grava as conversas, não mantém histórico e não envia telemetria. Use senhas exclusivas e convide pessoas de confiança. O protocolo ainda não passou por auditoria independente.

[Guia de uso](docs/pt-BR/uso.md) · [Segurança](SECURITY.md) · [Compilação](docs/pt-BR/desenvolvimento.md) · [Arquitetura](docs/pt-BR/arquitetura.md) · [AGPLv3](LICENSE)
