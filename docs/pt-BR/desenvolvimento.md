# Compilar, testar e distribuir

[Início](../../README.md) · [English](../en/build.md)

A referência desta versão é **Flutter 3.50.3**, fixado em [.fvmrc](../../app/.fvmrc), e Dart 3.14.3. Use o Flutter diretamente ou substitua `flutter` por `fvm flutter` e `dart` por `fvm dart`. Na raiz do repositório, entre em `app/` com `cd app` antes de executar os comandos desta página. As dependências de desenvolvimento exigem internet na primeira instalação.

## Ambiente comum

```bash
flutter doctor -v
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test hook tool
flutter analyze --no-pub
flutter test --no-pub -r expanded
```

O comando `flutter pub get` recria os arquivos de registro dos plugins e as configurações locais das plataformas. O diretório `build/` é gerado pelos testes e pela compilação. O arquivo `app/LICENSE` leva a licença para dentro do aplicativo e deve ser idêntico ao `LICENSE` da raiz.

O projeto usa a biblioteca Material que acompanha esta geração do Flutter pelo pacote [material_ui](https://pub.dev/packages/material_ui). Não há gerador de telas nem arquivos de tradução a sincronizar. Adicione idiomas em [strings.dart](../../app/lib/src/strings.dart), em `CFBundleLocalizations` dos dois projetos Apple e execute os testes de interface.

A primeira compilação nativa também é feita ao executar os testes. O [hook](../../app/hook/build.dart) extrai as fontes C de [sources.zip](../../app/native/sources.zip) no diretório de construção e usa o compilador do sistema ou do destino. A biblioteca resultante é empacotada pelo Flutter. Não há download de codecs pelo aplicativo.

## Linux

Em Debian ou Ubuntu, prepare as dependências do Flutter para desktop e do ícone da bandeja.

```bash
sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev libayatana-appindicator3-dev
flutter run -d linux
flutter build linux --release --no-pub
./build/linux/x64/release/bundle/lounge_talk
```

Mantenha as pastas `lib/` e `data/` ao lado do executável. A bandeja depende de suporte a AppIndicator no painel. O aplicativo usa Skia no Linux.

### AppImage

Para empacotar o executável no Arch Linux x86_64, instale também `desktop-file-utils`, `librsvg`, `licenses`, `libayatana-appindicator` e `libdbusmenu-gtk3`. Coloque [appimagetool-x86_64.AppImage](https://github.com/AppImage/appimagetool/releases) e [runtime-x86_64](https://github.com/AppImage/type2-runtime/releases) numa pasta externa e dê permissão de execução ao primeiro. O [script de empacotamento](../../app/tool/package_appimage.sh) verifica os hashes das ferramentas, inclui as bibliotecas da bandeja e compara o conteúdo extraído antes de entregar o AppImage em `build/`.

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

O [serviço de chamada](../../app/android/app/src/main/kotlin/org/loungetalk/lounge_talk/MainActivity.kt) só exibe o nome do aplicativo na notificação. A integração segue os [tipos de serviço em primeiro plano do Android](https://developer.android.com/develop/background-work/services/fgs/service-types). Em Android 17 ou mais recente, o app solicita a [permissão de rede local](https://developer.android.com/privacy-and-security/local-network-permission). A permissão de microfone é separada e permite entrar no mudo sem liberar a captura.

## macOS e iOS

Use um Mac com Xcode e as ferramentas de linha de comando configuradas. O macOS requer permissões de entrada de áudio e rede para o sandbox. Verifique os arquivos `macos/Runner/*.entitlements`. No iOS, o manifesto inclui o modo de áudio em segundo plano. A autorização do microfone usa o plugin de permissões e a descrição de uso em `Info.plist`.

```bash
flutter build macos --release --no-pub
flutter build ios --release --no-codesign --no-pub
```

O app macOS fica em `build/macos/Build/Products/Release/LoungeTalk.app`. A compilação iOS sem assinatura em `build/ios/iphoneos/Runner.app` serve para validação de construção. Para instalar em aparelho físico, configure a equipe de assinatura e o identificador no Xcode pelo projeto `ios/Runner.xcworkspace`.

A [documentação de privacidade de rede da Apple](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy) exige a capacidade especial `com.apple.developer.networking.multicast` para broadcast no iOS. A configuração padrão usa convite ou IP explícito. Se a equipe obtiver a capacidade, inclua-a no perfil e nos entitlements assinados antes de compilar com `--dart-define=IOS_BROADCAST=true`. O parâmetro sozinho não concede a permissão.

## Testes e capturas

Os [testes](../../app/test/) cobrem a autenticação, o áudio Opus, a rede, os convites e a interface. Deixe a porta UDP 42850 livre. Para reproduzir as oito capturas dos READMEs, execute separadamente

```bash
flutter test --no-pub --dart-define=GALLERY=true test/screenshots.dart
```

O [script](../../app/test/screenshots.dart) conecta quatro clientes pela interface de rede local da própria máquina, com nomes fictícios e áudio virtual. O Flutter renderiza as telas em português e inglês, inclusive o formato estreito de celular. As imagens ficam em `build/previews/`.

Antes de distribuir, confira também microfones e câmeras reais, as permissões do sistema, o retorno do segundo plano e uma conversa entre redes diferentes. Para comparar convites, abra o QR em um aparelho e cole o texto em outro. Os dois devem exibir o mesmo nome e destino antes da confirmação.

O [fluxo de integração](../../.github/workflows/build.yml) inclui cinco plataformas. A distribuição desta versão oferece o AppImage para Linux e o APK para Android.

## Proveniência das dependências nativas

O repositório contém fontes compactados, sem binários pré-compilados de áudio. A seleção usa as listas portáteis de ponto flutuante do Opus, os cabeçalhos, a autoria e a licença. Para reproduzir o arquivo, obtenha os dois itens a seguir e confira o SHA-256 antes de extrair.

| Arquivo | SHA-256 |
| --- | --- |
| [Opus 1.6.1](https://opus-codec.org/downloads/) | `6ffcb593207be92584df15b32466ed64bbec99109f007c82205f0194572411a1` |
| [miniaudio.h 0.11.26](https://github.com/mackron/miniaudio/releases/tag/0.11.26) | `6b376c7fbb1352ba1e0e432ab66069b335ea9405e45cb6c30b97ef0f3c9c3e0e` |

Coloque `opus-1.6.1/` extraído e `miniaudio.h` na mesma pasta. Execute `dart tool/vendor.dart /caminho/da/pasta` em `app/`. O [script](../../app/tool/vendor.dart) substitui `native/sources.zip`. Se atualizar versões, revise a seleção de fontes, os hashes e os avisos do app.

As licenças de [Opus](../../app/assets/opus-license.txt), [miniaudio](../../app/assets/miniaudio-license.txt) e [Manrope](../../app/assets/fonts/OFL.txt) são preservadas, juntamente com os avisos gerados pelo Flutter. A tela **Configurações → Licenças** disponibiliza os textos no aplicativo.
