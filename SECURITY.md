# Segurança e privacidade

[English](#security-and-privacy) · [Início](README.md)

Use o LoungeTalk com pessoas de confiança. Esta é uma versão inicial e o protocolo ainda não passou por auditoria independente.

- **Quem entra.** A senha é compartilhada. Ela permite entrar na sala, mas não comprova a identidade dos participantes. Use uma senha diferente a cada sessão. Se ela vazar, encerre a sala e crie outra.
- **Quem ouve.** O áudio e os controles são cifrados entre cada convidado e o anfitrião. O anfitrião decifra e redistribui o áudio. Qualquer participante pode gravar a conversa fora do app.
- **Quem vê o IP.** O anfitrião e cada convidado veem o endereço usado entre eles. Convites com IP expõem o endereço a quem receber o QR ou o texto. A descoberta local envia um pedido genérico pela rede. Horários e volume de tráfego podem ser observados.
- **O que fica.** O app não grava áudio nem guarda senhas ou histórico. A sessão libera os recursos quando termina. Arquivos exportados, histórico da área de transferência e cópias temporárias do sistema podem permanecer. Não há garantia de apagamento forense da memória.

O leitor de QR funciona localmente. Confira a origem e o destino antes de entrar. Envie a senha separadamente. A câmera só abre quando solicitada.

[Protocolo e criptografia](docs/pt-BR/arquitetura.md) · [Testes](app/test/)

## Relatar uma falha

Use **Security → Report a vulnerability** se essa opção estiver disponível no GitHub. Caso contrário, peça um canal privado ao mantenedor sem publicar a falha. Envie a versão do app, o sistema, o impacto e passos para reproduzir com dados fictícios. Oculte senhas, endereços reais e gravações.

# Security and privacy

[Português](#segurança-e-privacidade) · [Home](README.en.md)

Use LoungeTalk with people you trust. This is an early release. The protocol has not been independently audited.

- **Access.** A shared password grants room access. It cannot verify anyone's identity. Use a fresh password for each session. If it leaks, close the room and create another one.
- **Audio.** Voice and control data are encrypted between each guest and the host. The host decrypts and forwards audio. Any participant can record a call outside the app.
- **Network visibility.** The host and each guest can see the address used between them. Direct invites expose the host address to anyone who reads the QR code or text. Local discovery broadcasts a generic request. Timing and traffic volume can be observed.
- **Retention.** LoungeTalk does not record audio, save passwords, or maintain a call history. The session releases resources when it ends. Exported files, clipboard history, and temporary operating system copies may remain. Forensic erasure of memory is not guaranteed.

QR codes are read locally. Check the sender and destination before joining. Share the password separately. The camera opens only on request.

[Protocol and cryptography](docs/en/architecture.md) · [Tests](app/test/)

## Report a vulnerability

Use **Security → Report a vulnerability** if available on GitHub. Otherwise, ask the maintainer for a private channel without disclosing the vulnerability publicly. Include the app version, operating system, impact, and steps to reproduce with fictional data. Omit passwords, real addresses, and recordings.
