# LoungeTalk

Salas de voz para **até oito pessoas**, sem contas ou servidor central. Crie um Lounge no seu aparelho, envie o convite aos amigos e converse enquanto joga ou navega. Quando o anfitrião encerra a sala, a sessão termina para todos.

[Baixar para Linux e Android](https://github.com/danielescada/LoungeTalk/releases/latest) · [Guia de uso](docs/uso.md) · [Compilar e testar](docs/desenvolvimento.md)

<picture>
  <source media="(max-width: 600px)" srcset="docs/imagens/celular.png">
  <img src="docs/imagens/inicio.png" alt="Criação de um Lounge com os botões para gerar nome e senha" width="840">
</picture>

## Na conversa

- Convites por QR ou texto, com descoberta na rede local ou conexão direta por IP.
- Áudio Opus com três níveis de qualidade, seleção de microfone e saída de som.
- Comece no mudo, silencie alguém só para você ou ajuste o volume de cada voz.
- Minimize para a bandeja no desktop. Escolha entre sete idiomas e os temas claro, escuro e OLED.

| Participantes e volume | Convite por QR |
| --- | --- |
| ![Sala com quatro participantes e controles individuais](docs/imagens/sala.png) | ![Convite local com QR e opção de copiar o texto](docs/imagens/convite.png) |

## Segurança e privacidade

- **Acesso por senha.** Gere uma senha aleatória de 32 caracteres e envie-a separadamente. O convite não inclui a senha.
- **Áudio cifrado.** Cada convidado se conecta ao anfitrião, que decifra o áudio e o cifra novamente para os demais. A conexão direta revela os IPs entre o anfitrião e cada convidado.
- **Sem histórico.** O app não grava as conversas, não salva senhas e não envia telemetria. Convites salvos ou copiados ficam sob seu controle.

Pela internet, o anfitrião precisa receber conexões em **UDP 42850**. Use o Lounge com pessoas de confiança. A implementação ainda não passou por auditoria independente.

[Modelo de segurança](SECURITY.md) · [Arquitetura](docs/arquitetura.md) · [Licença AGPLv3](LICENSE)
