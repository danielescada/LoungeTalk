# Segurança e privacidade

[English](#security-and-privacy) · [Início](README.md)

Use o LoungeTalk com pessoas de confiança. Esta é uma versão inicial e o protocolo ainda não passou por auditoria independente.

- **Quem entra.** A senha é compartilhada. Ela permite entrar na sala, mas não comprova a identidade dos participantes. Use uma senha diferente a cada sessão. Se ela vazar, encerre a sala e crie outra.
- **Quem ouve.** O áudio e os controles são cifrados entre cada convidado e o anfitrião. O anfitrião decifra e redistribui o áudio. Qualquer participante pode gravar a conversa fora do app.
- **Volume e silêncio.** Desde a 0.0.6, o anfitrião recebe um pedido cifrado para interromper os fluxos que você silenciou. Ele pode saber quais vozes você silenciou ou se pausou todo o áudio. Ajustes de volume acima de zero ficam no seu aparelho.
- **Quem vê o IP.** O anfitrião e cada convidado veem o endereço usado entre eles. O convite comum criptografado protege o endereço até a abertura. Convites antigos com IP mostram o endereço em texto aberto. A descoberta local envia um pedido genérico pela rede. Horários e volume de tráfego podem ser observados.
- **O que fica.** O app não grava áudio nem guarda senhas ou histórico. A sessão libera os recursos quando termina. Arquivos exportados, histórico da área de transferência e cópias temporárias do sistema podem permanecer. Não há garantia de apagamento forense da memória.

**Convite comum (0.0.7 ou posterior)** — O nome e o destino ficam criptografados no QR e no texto. Quem guardar uma cópia pode tentar adivinhar a senha sem contatar o anfitrião. Use o gerador de 32 caracteres e envie a senha por outro canal. Uma cópia e a senha ainda revelam o destino depois que a sala fecha.

**Convite de uso único** — O convite completo contém sua própria chave. Qualquer pessoa com o texto ou a imagem pode ler o destino mesmo após o vencimento. Só a primeira entrada em até dez minutos é aceita, sem a senha da sala. Compartilhe em privado. Trancar a sala invalida todos os convites de uso único pendentes. Destrancar permite novas entradas pela senha original. O bloqueio preserva quem já está na sala, inclusive durante a janela de reconexão.

O leitor de QR funciona localmente. Confira a origem e o destino antes de entrar. Para convites comuns, envie a senha separadamente. A câmera só abre quando solicitada.

[Protocolo e criptografia](docs/pt-BR/arquitetura.md) · [Testes](app/test/)

## Relatar uma falha

Use **Security → Report a vulnerability** se essa opção estiver disponível no GitHub. Caso contrário, peça um canal privado ao mantenedor sem publicar a falha. Envie a versão do app, o sistema, o impacto e passos para reproduzir com dados fictícios. Oculte senhas, endereços reais e gravações.

# Security and privacy

[Português](#segurança-e-privacidade) · [Home](README.en.md)

Use LoungeTalk with people you trust. This is an early release. The protocol has not been independently audited.

- **Access.** A shared password grants room access. It cannot verify anyone's identity. Use a fresh password for each session. If it leaks, close the room and create another one.
- **Audio.** Voice and control data are encrypted between each guest and the host. The host decrypts and forwards audio. Any participant can record a call outside the app.
- **Playback preferences.** Since 0.0.6, the host receives an encrypted request to stop forwarding muted streams. The host can tell which voices you muted or if you paused all playback. Positive volume levels remain local.
- **Network visibility.** The host and each guest can see the address used between them. Regular encrypted invites protect the address until opened. Older direct links expose the address in plain text. Local discovery broadcasts a generic request. Timing and traffic volume can be observed.
- **Retention.** LoungeTalk does not record audio, save passwords, or maintain a call history. The session releases resources when it ends. Exported files, clipboard history, and temporary operating system copies may remain. Forensic erasure of memory is not guaranteed.

**Regular invitations (0.0.7 and later)** — The QR and text encrypt the room name and destination. Someone who keeps a copy can try password guesses offline. Use the 32-character generator and send the password through a separate channel. A saved copy and the password still reveal the destination after the room closes.

**One-time invitations** — The complete invite contains its own key. Anyone with the text or image can read the destination even after expiry. The host accepts only the first admission within ten minutes, without the room password. Share privately. Locking revokes all unused one-time invitations. Unlocking allows password access again. Existing participants retain their sessions, including during the reconnection window.

QR codes are read locally. Check the sender and destination before joining. For regular invites, share the password separately. The camera opens only on request.

[Protocol and cryptography](docs/en/architecture.md) · [Tests](app/test/)

## Report a vulnerability

Use **Security → Report a vulnerability** if available on GitHub. Otherwise, ask the maintainer for a private channel without disclosing the vulnerability publicly. Include the app version, operating system, impact, and steps to reproduce with fictional data. Omit passwords, real addresses, and recordings.
