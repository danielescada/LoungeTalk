# Compilar, testar e distribuir

A referência desta versão é **Flutter 3.50.3**, fixado em [.fvmrc](../app/.fvmrc), e Dart 3.14.3. Use o Flutter diretamente ou substitua `flutter` por `fvm flutter` e `dart` por `fvm dart`. Na raiz do repositório, entre em `app/` com `cd app` antes de executar os comandos desta página. As dependências de desenvolvimento exigem internet na primeira instalação.

## Ambiente comum

```bash
flutter doctor -v
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test hook tool
flutter analyze --no-pub
flutter test --no-pub -r expanded
```

O comando `flutter pub get` recria os arquivos de registro dos plugins e as configurações locais das plataformas. O diretório `build/` é gerado pelos testes e pela compilação. O arquivo `app/LICENSE` leva a licença para dentro do aplicativo e deve ser idêntico ao `LICENSE` da raiz.

O projeto usa a biblioteca Material que acompanha esta geração do Flutter pelo pacote [material_ui](https://pub.dev/packages/material_ui). Não há gerador de telas nem arquivos de tradução a sincronizar. Adicione idiomas em [strings.dart](../app/lib/src/strings.dart), em `CFBundleLocalizations` dos dois projetos Apple e execute os testes de interface.

A primeira compilação nativa também é feita ao executar os testes. O [hook](../app/hook/build.dart) extrai as fontes C de [sources.zip](../app/native/sources.zip) no diretório de construção e usa o compilador do sistema ou do destino. A biblioteca resultante é empacotada pelo Flutter. Não há download de codecs pelo aplicativo.

## Linux

Em Debian ou Ubuntu, prepare as dependências do Flutter para desktop e do ícone da bandeja.

```bash
sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev libayatana-appindicator3-dev
flutter run -d linux
flutter build linux --release --no-pub
./build/linux/x64/release/bundle/lounge_talk
```

O binário incluído na entrega foi produzido em Arch Linux x64. Ele requer glibc 2.34 ou mais recente, GTK 3, libayatana-appindicator3 e uma pilha de áudio disponível, como PulseAudio ou PipeWire com compatibilidade PulseAudio. Se faltarem bibliotecas ou a versão local de glibc for antiga, compile no sistema de destino. Copie o diretório `bundle` inteiro. Para diagnosticar dependências ausentes, use `ldd ./lounge_talk` no pacote que você compilou.

O Linux usa Skia nesta versão. A renderização de gradientes com o outro backend apresentou uma faixa escura no monitor virtual. A bandeja usa o serviço StatusNotifierWatcher do painel. O plugin [desktop_tray](https://pub.dev/packages/desktop_tray) está marcado como descontinuado no pub.dev. O arquivo de versões fixa a implementação testada. Antes de atualizar ou substituir o plugin, valide em especial o retorno da bandeja e o encerramento da chamada.

### AppImage

Para empacotar o executável no Arch Linux x86_64, instale também `desktop-file-utils`, `librsvg`, `licenses`, `libayatana-appindicator` e `libdbusmenu-gtk3`. Coloque [appimagetool-x86_64.AppImage](https://github.com/AppImage/appimagetool/releases) e [runtime-x86_64](https://github.com/AppImage/type2-runtime/releases) numa pasta externa e dê permissão de execução ao primeiro. O [script de empacotamento](../app/tool/package_appimage.sh) verifica os hashes das ferramentas, inclui as bibliotecas da bandeja e compara o conteúdo extraído antes de entregar o AppImage em `build/`.

```bash
flutter build linux --release --no-pub
bash tool/package_appimage.sh /caminho/das/ferramentas
```

## Windows

No Windows, use o Visual Studio com as ferramentas de desenvolvimento desktop em C++, incluindo o SDK do Windows. Confirme a configuração em `flutter doctor -v`. Execute `flutter build windows --release --no-pub` e distribua o diretório `build/windows/x64/runner/Release` completo. Teste o microfone nas permissões de privacidade do Windows e o retorno pelo ícone de notificação.

## Android

Esta versão foi compilada com JDK 21, SDK Platform Android 37.0, Build Tools 37.0.0, NDK 28.2.13676358 e Gradle 9.5.0. A API mínima é 24. O Flutter também pode solicitar a plataforma 36 para dependências. Prepare o ambiente com as [ferramentas oficiais](https://developer.android.com/tools/sdkmanager) e revise os termos do SDK.

```bash
sdkmanager 'platform-tools' 'platforms;android-37.0' 'platforms;android-36' 'build-tools;37.0.0' 'build-tools;36.0.0' 'ndk;28.2.13676358'
flutter build apk --release --no-pub
```

O APK universal fica em `build/app/outputs/flutter-apk/app-release.apk`. Para criar pacotes menores, use `--split-per-abi`. O Gradle usa uma chave de desenvolvimento para testes e integração contínua. A distribuição pública usa uma chave própria. Para gerar uma distribuição independente, assine o APK de teste com a sua chave usando `apksigner sign` e confirme a assinatura com `apksigner verify --verbose --print-certs`. Guarde uma cópia protegida da chave e da senha fora do Git para assinar atualizações.

O [serviço de chamada](../app/android/app/src/main/kotlin/org/loungetalk/lounge_talk/MainActivity.kt) só exibe o nome do aplicativo na notificação. A integração segue os [tipos de serviço em primeiro plano do Android](https://developer.android.com/develop/background-work/services/fgs/service-types). Em Android 17 ou mais recente, o app solicita a [permissão de rede local](https://developer.android.com/privacy-and-security/local-network-permission). A permissão de microfone é separada e permite entrar no mudo sem liberar a captura.

## macOS e iOS

Use um Mac com Xcode e as ferramentas de linha de comando configuradas. O macOS requer permissões de entrada de áudio e rede para o sandbox. Verifique os arquivos `macos/Runner/*.entitlements`. No iOS, o manifesto inclui o modo de áudio em segundo plano. A autorização do microfone usa o plugin de permissões e a descrição de uso em `Info.plist`.

```bash
flutter build macos --release --no-pub
flutter build ios --release --no-codesign --no-pub
```

O app macOS fica em `build/macos/Build/Products/Release/LoungeTalk.app`. A compilação iOS sem assinatura em `build/ios/iphoneos/Runner.app` serve para validação de construção. Para instalar em aparelho físico, configure a equipe de assinatura e o identificador no Xcode pelo projeto `ios/Runner.xcworkspace`.

A [documentação de privacidade de rede da Apple](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy) exige a capacidade especial `com.apple.developer.networking.multicast` para broadcast no iOS. A configuração padrão usa convite ou IP explícito. Se a equipe obtiver a capacidade, inclua-a no perfil e nos entitlements assinados antes de compilar com `--dart-define=IOS_BROADCAST=true`. O parâmetro sozinho não concede a permissão.

## Testes e revisão

```bash
flutter test --no-pub -r expanded --dart-define=GALLERY=true --dart-define=MEASURE=true
```

As capturas ficam em `build/previews`. Os dados exibidos são fictícios. Os testes usam dispositivos virtuais e clientes locais. A busca por broadcast do teste Linux é restrita ao loopback. O teste de duas instâncias usa UDP 42850 no loopback. Feche uma sala já aberta nessa máquina antes da execução.

| Teste | Verificação |
| --- | --- |
| [native](../app/test/native_test.dart) | Captura e saída virtuais, ciclo de vida dos buffers |
| [secure](../app/test/secure_test.dart) | Autenticação mútua, senha incorreta, alteração e repetição |
| [lounge](../app/test/lounge_test.dart) | Convites, três participantes, mudo, encaminhamento e encerramento |
| [transport](../app/test/transport_test.dart) | Entrada via texto e PNG, senha incorreta e Opus nos dois sentidos entre clientes IPv4 e IPv6 quando disponíveis |
| [resilience](../app/test/resilience_test.dart) | Descoberta local nos dois formatos, IP sem resposta, perda de pacotes, cancelamento, lotação e nova admissão |
| [session](../app/test/session_test.dart) | Isolates, reabertura, controles, DTX e filas |
| [bandwidth](../app/test/bandwidth_test.dart) | Orçamento por fluxo com ruído e silêncio sintéticos |
| [invite](../app/test/invite_test.dart) | Dados aleatórios, QR em PNG, acentos, IPv4 e IPv6, rotação, preenchimento de linhas e rejeição de outros URLs |
| [ui](../app/test/ui_test.dart) | Idiomas, telas, temas, campos gerados, comparação do QR renderizado com o texto copiado, destino enviado à sessão, qualidade e saída |

A leitura de imagens usa [file_selector](https://pub.dev/packages/file_selector), a câmera do celular usa [camera](https://pub.dev/packages/camera) e o código QR é produzido por [qr](https://pub.dev/packages/qr) e lido com [zxing2](https://pub.dev/packages/zxing2). No macOS o sandbox permite leitura e escrita de arquivos selecionados pelo usuário. Em dispositivos móveis a câmera é opcional. Teste o acesso concedido e negado, a leitura girada, a troca de app e o retorno ao formulário. Confirme que nenhum convite dispara a conexão sem o botão de entrada.

### Verificação dos convites sem internet

Durante o desenvolvimento, três instâncias do executável Linux rodaram em ambientes de rede isolados com interfaces virtuais, sem rota externa. Para reproduzir o teste em três aparelhos, conecte-os a uma rede local isolada e use o endereço do anfitrião nessa rede.

1. Abra uma sala, escolha **Convidar → Com IP**, informe o endereço e copie o convite. Faça uma captura do QR sem alterar o IP.
2. No segundo aparelho, cole o texto. No terceiro, abra a imagem pelo leitor. Confira o mesmo nome, endereço e porta nos dois. Nenhum deles deve entrar antes da confirmação.
3. Use a mesma senha nos dois e entre com apelidos distintos. Verifique se as três telas mostram as mesmas três pessoas. Encerre pelo anfitrião. Os dois convidados devem voltar ao início.

Esse teste foi feito com microfones silenciados. O transporte de áudio foi verificado separadamente com quadros Opus nos testes automatizados.

### Validação em aparelhos

Antes de publicar, valide em dois ou mais aparelhos reais.

1. Teste uma sala com fones, um convidado no mudo e troca de entrada USB. Confirme no indicador do sistema que o microfone fecha ao silenciar.
2. Repita em redes independentes com o endereço público do anfitrião. Confira atraso, inteligibilidade, cortes e retorno em cada nível de qualidade.
3. Teste mudança de rede, queda de conexão, bloqueio de tela, revogação de permissão, retomada do ícone e encerramento forçado. Uma troca de IP requer nova entrada.
4. Meça CPU e memória em repouso, em fala simultânea e na bandeja por período prolongado. Observe se o sistema suspende o host em segundo plano.
5. Solicite revisão independente do protocolo, da integração nativa e da distribuição assinada.

O [fluxo de integração](../.github/workflows/build.yml) prepara compilações separadas nas cinco plataformas, com análise e testes no Linux. Os artefatos de teste incluem os fontes. O fluxo não envia versões para lojas.

## Proveniência das dependências nativas

O repositório contém fontes compactados, sem binários pré-compilados de áudio. A seleção usa as listas portáteis de ponto flutuante do Opus, os cabeçalhos, a autoria e a licença. Para reproduzir o arquivo, obtenha os dois itens a seguir e confira o SHA-256 antes de extrair.

| Arquivo | SHA-256 |
| --- | --- |
| [Opus 1.6.1](https://opus-codec.org/downloads/) | `6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1` |
| [miniaudio.h 0.11.26](https://github.com/mackron/miniaudio/releases/tag/0.11.26) | `6b376c7fbb1352ba1e0e432ab66069b335ea9405e45cb6c30b97ef0f3c9c3e0e` |

Coloque `opus-1.6.1/` extraído e `miniaudio.h` na mesma pasta. Execute `dart tool/vendor.dart /caminho/da/pasta` em `app/`. O [script](../app/tool/vendor.dart) substitui `native/sources.zip`. Se atualizar versões, revise a seleção de fontes, os hashes e os avisos do app.

As licenças de [Opus](../app/assets/opus-license.txt), [miniaudio](../app/assets/miniaudio-license.txt) e [Manrope](../app/assets/fonts/OFL.txt) são preservadas, juntamente com os avisos gerados pelo Flutter. A tela **Configurações → Licenças** disponibiliza os textos no aplicativo.
