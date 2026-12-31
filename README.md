# LoungeTalk

**Português** · [English](README.en.md)

Converse por voz com **até oito pessoas** enquanto joga, estuda ou navega. Quem abre o Lounge hospeda a conversa no próprio aparelho. Ninguém precisa criar uma conta. Quando o anfitrião encerra a sala, a chamada termina para todos.

**[Baixar a v0.0.7](https://github.com/danielescada/LoungeTalk/releases/tag/v0.0.7)** · [Linux x86_64 (AppImage)](https://github.com/danielescada/LoungeTalk/releases/download/v0.0.7/LoungeTalk-0.0.7-Linux-x86_64.AppImage) · [Android (APK)](https://github.com/danielescada/LoungeTalk/releases/download/v0.0.7/LoungeTalk-0.0.7-Android-universal.apk)

<picture>
  <source media="(max-width: 600px)" srcset="docs/screenshots/pt-BR/mobile.png">
  <img src="docs/screenshots/pt-BR/room.png" alt="Sala Noite de jogos com quatro participantes, um microfone desligado e volumes individuais" width="820">
</picture>

## Como conversar

1. Em **Criar Lounge**, escolha um nome e uma senha. Clique no ícone de dado para gerar 32 letras e números aleatórios. Guarde a senha e clique em **Abrir Lounge**.
2. Em **Convidar**, escolha **Local sem IP** na mesma rede ou **Com IP** pela internet. Mostre o QR ou copie o texto. Envie a senha separadamente ou gere um **convite de uso único** válido por dez minutos.
3. Quem recebe escolhe **Entrar** e lê o QR ou cola o convite. Se o convite for criptografado e comum, digite a senha e selecione **Abrir convite**. Confira a sala e selecione **Entrar no Lounge**.

Convites criptografados exigem a [v0.0.7](docs/pt-BR/desenvolvimento.md) ou posterior. Os de uso único abrem sem senha. Quem tiver uma cópia poderá ver o destino, então compartilhe em privado.

| Criar a sala | Convidar amigos |
| --- | --- |
| ![Nome, senha e apelido na tela de criação](docs/screenshots/pt-BR/start.png) | ![QR de um convite local e botão para copiar o texto](docs/screenshots/pt-BR/invite.png) |

Ajuste o volume de cada voz ou silencie tudo. Com o microfone desligado, segure o botão de voz para falar. O anfitrião pode trancar o Lounge. Se a rede cair, o app tenta reconectar por até 30 segundos.

Há três níveis de qualidade e o modo **Auto**, sete idiomas e temas claro, escuro e OLED. No desktop, use a bandeja do sistema e os atalhos opcionais F8, F9 e F10.

## Privacidade

Cada convidado se conecta diretamente ao anfitrião por um canal cifrado. O anfitrião ouve e redistribui o áudio. Os dois lados veem o IP usado na conexão. Pela internet, o anfitrião precisa receber tráfego **UDP na porta 42850**.

O app não grava as conversas, não mantém histórico e não envia telemetria. Use senhas exclusivas e convide pessoas de confiança. O protocolo ainda não passou por auditoria independente.

[Guia de uso](docs/pt-BR/uso.md) · [Segurança](SECURITY.md) · [Compilação](docs/pt-BR/desenvolvimento.md) · [Arquitetura](docs/pt-BR/arquitetura.md) · [AGPLv3](LICENSE)
