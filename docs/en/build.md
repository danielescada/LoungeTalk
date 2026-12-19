# Build and test

[English README](../../README.en.md) · [Português](../pt-BR/desenvolvimento.md)

## Start here

Use Flutter **3.50.3** with Dart **3.14.3**, pinned in [app/.fvmrc](../../app/.fvmrc). With FVM, replace `flutter` with `fvm flutter` and `dart` with `fvm dart`. Start at the repository root and keep the terminal in `app/` for the rest of the commands.

```bash
cd app
flutter doctor -v
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub -r expanded
```

The first build needs a C compiler. The [build hook](../../app/hook/build.dart) compiles Opus and miniaudio from [the bundled sources](../../app/native/sources.zip). The app does not download audio libraries at runtime.

## Platforms

| Target | Tools | Build from `app/` |
| --- | --- | --- |
| Linux | Clang, CMake, Ninja, pkg-config, GTK 3, Ayatana AppIndicator | `flutter build linux --release --no-pub` |
| Android | JDK 21, SDK 37.0 and 36, Build Tools 37.0.0 and 36.0.0, NDK 28.2.13676358 | `flutter build apk --release --no-pub` |
| Windows | Visual Studio with Desktop development with C++ and Windows SDK | `flutter build windows --release --no-pub` |
| macOS | macOS and Xcode | `flutter build macos --release --no-pub` |
| iOS | macOS and Xcode | `flutter build ios --release --no-codesign --no-pub` |

**Linux.** On Debian or Ubuntu, install the development packages and run the full bundle with its `lib/` and `data/` directories.

```bash
sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev libayatana-appindicator3-dev
flutter build linux --release --no-pub
./build/linux/x64/release/bundle/lounge_talk
```

For an AppImage on Arch Linux x86_64, also install `desktop-file-utils`, `librsvg`, `licenses`, `libayatana-appindicator` and `libdbusmenu-gtk3`. Put [appimagetool-x86_64.AppImage](https://github.com/AppImage/appimagetool/releases) and [runtime-x86_64](https://github.com/AppImage/type2-runtime/releases) in a separate folder. Make appimagetool executable. Run `bash tool/package_appimage.sh /path/to/tools`. The [script](../../app/tool/package_appimage.sh) verifies both tools and the extracted package before placing it in `build/`.

**Android.** The universal APK is in `build/app/outputs/flutter-apk/`. Local and CI builds use a development key. Sign public updates with the same private key as the previous release and verify them with `apksigner verify --verbose --print-certs`. Keep keys and passwords out of Git.

**Apple platforms.** Sign the iOS app in Xcode for device testing. Use a direct IP invite on iOS by default. LAN broadcast requires Apple's multicast entitlement.

## Verify changes

The [tests](../../app/test/) use virtual audio devices and local UDP sockets. Leave UDP 42850 free. To generate the eight English and Portuguese screenshots in `build/previews/`, run the capture script separately.

```bash
flutter test --no-pub --dart-define=GALLERY=true test/screenshots.dart
```

The [capture script](../../app/test/screenshots.dart) connects four clients on loopback using fictional names and virtual audio. The narrow layout is rendered by Flutter. Test real microphones, mobile cameras, background calls and separate internet connections on the target devices.

The [build workflow](../../.github/workflows/build.yml) covers all five targets. Only the Linux AppImage and Android APK are published for this release. See the [architecture](architecture.md) and [native source hashes](../pt-BR/desenvolvimento.md#proveniência-das-dependências-nativas) for implementation details.
