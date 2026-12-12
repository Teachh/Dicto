# Dicto

Dictado por voz a texto **100 % local y open source** para macOS (Apple Silicon, macOS 14+). Vive en la barra de menú y escribe lo que dictas en la app activa (Claude, VS Code, navegador, Slack…).

- Transcripción con [WhisperKit](https://github.com/argmaxinc/WhisperKit), modelo `openai_whisper-large-v3_turbo`.
- El audio nunca sale de tu Mac. La única conexión de red es la descarga del modelo (Hugging Face) la primera vez.
- Atajo global configurable (por defecto `⌥ Space`), vocabulario personalizado y pegado automático.

## Uso

1. Pulsa `⌥ Space` → empieza a grabar (icono en la barra de menú + HUD flotante).
2. Pulsa `⌥ Space` otra vez → transcribe y pega el texto donde esté el cursor. El portapapeles original se restaura a los ~150 ms.

Desde el menú: estado y progreso del modelo, última transcripción (con «Copiar de nuevo»), Ajustes y Salir.

### Permisos

| Permiso | Para qué | Dónde |
|---|---|---|
| Micrófono | Grabar tu voz | Se pide al primer dictado |
| Accesibilidad | Simular `⌘V` | Se pide al abrir la app |

Ambos se pueden revisar y abrir desde **Ajustes › General**. Sin Accesibilidad, Dicto deja el texto en el portapapeles y te avisa.

### Vocabulario personalizado

En **Ajustes › Vocabulario** añades términos (`Efimer`) y, opcionalmente, variantes mal transcritas (`efímero, efimer`). Se aplica en dos capas:

1. **Sesgo en inferencia:** los términos se tokenizan con el tokenizer del modelo y se pasan como `promptTokens` en cada transcripción (límite ~200 tokens; si te pasas, los últimos términos se omiten del sesgo).
2. **Reemplazo posterior:** cada variante (y las variantes de mayúsculas del propio término) se sustituye por el término exacto, respetando límites de palabra, antes de pegar.

Se guarda en `~/Library/Application Support/Dicto/vocabulary.json`; se puede importar y exportar (JSON) desde la misma pestaña.

## Compilar en local

Requisitos: Mac con Apple Silicon, macOS 14+, Swift 5.10+ (Xcode o Command Line Tools).

```bash
swift build                    # debug
swift run Dicto                # ejecuta sin empaquetar (el permiso de micrófono se asocia a tu terminal)
scripts/build_app.sh           # genera build/Dicto.app (release, icono, firma ad-hoc)
open build/Dicto.app
```

También puedes abrir `Package.swift` directamente en Xcode.

`build_app.sh` convierte `assets/icon.png` (cuadrado, ≥ 1024 px) en `AppIcon.icns` con `sips` + `iconutil`, copia los resource bundles de SwiftPM al `.app` y firma en modo ad-hoc (`codesign --force --deep --sign -`).

### Versiones de dependencias

| Dependencia | Versión | Motivo |
|---|---|---|
| WhisperKit | `0.14.1` (exacta) | Las versiones ≥ 0.15 arrastran `swift-jinja` 2.x (tools 6.0) y las 1.x usan APIs de Swift 6 / SDK macOS 15. `0.14.1` compila con Swift 5.10 y el SDK de macOS 14. |
| KeyboardShortcuts | `1.15.0` (exacta) | Desde 1.16 usa `#Preview`, que no compila sin Xcode completo; 2.x y 3.x requieren tools 6.1+. |

Con Xcode 16+ / Swift 6 puedes subirlas (`WhisperKit` 1.x, `KeyboardShortcuts` 2.x/3.x) cambiando `Package.swift` y comprobando que sigue compilando.

## Publicar una release e instalar con Homebrew

Se necesita un repo para el código (`Teachh/Dicto`) y otro para el tap (`Teachh/homebrew-dicto`).

```bash
# 1. Versión y paquete
echo "0.1.0" > VERSION
scripts/package_release.sh          # build/Dicto-0.1.0.zip + sha256

# 2. Tag y GitHub Release con el zip
git tag v0.1.0 && git push origin main v0.1.0
gh release create v0.1.0 build/Dicto-0.1.0.zip --title "Dicto 0.1.0" --notes "Primera versión"

# 3. Tap (una sola vez)
gh repo create Teachh/homebrew-dicto --public --clone
mkdir -p homebrew-dicto/Casks && cp Casks/dicto.rb homebrew-dicto/Casks/dicto.rb
#    edita version y sha256 en homebrew-dicto/Casks/dicto.rb con lo que imprimió package_release.sh
cd homebrew-dicto && git add . && git commit -m "dicto 0.1.0" && git push

# 4. Instalar en cualquier Mac
brew tap teachh/dicto
brew install --cask dicto
```

Para una nueva versión: sube `VERSION`, repite 1 y 2, y actualiza `version` y `sha256` en el cask del tap.

El nombre de usuario y el bundle id (`com.teachh.dicto`, en `Resources/Info.plist` y en `zap` del cask) son los valores por defecto: cámbialos si usas otra cuenta.

### Limitaciones de la distribución sin Developer ID

- La app solo está firmada en modo ad-hoc (sin notarizar). El cask quita el atributo de cuarentena en `postflight` para que Gatekeeper no la bloquee.
- Cada versión nueva tiene una firma distinta, así que macOS puede pedir de nuevo el permiso de **Accesibilidad** tras actualizar (quita Dicto de la lista y vuelve a añadirlo si el pegado deja de funcionar).

## Estructura

```
Package.swift
Resources/Info.plist            # LSUIElement, NSMicrophoneUsageDescription, versión
Sources/Dicto/
  DictoApp.swift                # MenuBarExtra, menú y ventana de Ajustes
  AppController.swift           # máquina de estados (idle/downloadingModel/recording/transcribing/error)
  AudioRecorder.swift           # AVAudioEngine → Float32 16 kHz mono
  TranscriptionService.swift    # WhisperKit + promptTokens del vocabulario
  VocabularyStore.swift         # modelo, persistencia JSON y post-procesado
  PasteService.swift            # portapapeles + ⌘V con CGEvent
  FloatingHUD.swift             # NSPanel no activante
  SettingsView.swift            # General (atajo, idioma, permisos) y Vocabulario
  Permissions.swift             # estado de Micrófono y Accesibilidad
scripts/build_app.sh  scripts/package_release.sh
Casks/dicto.rb                  # plantilla para el repo homebrew-dicto
```

## Desinstalar

```bash
brew uninstall --zap --cask dicto   # elimina también ~/Library/Application Support/Dicto (incluye el modelo, ~1.5 GB)
```
