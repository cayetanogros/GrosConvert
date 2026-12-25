# GrosConvert

Español · [English](README.en.md)

<p align="center"><a href="https://cdn.jsdelivr.net/gh/cayetanogros/GrosConvert@main/docs/grosconvert-es.mp4"><img src="docs/img/video-es.jpg" width="820" alt="Ver el vídeo de GrosConvert, 50 segundos"></a><br><a href="https://cdn.jsdelivr.net/gh/cayetanogros/GrosConvert@main/docs/grosconvert-es.mp4">▶ Ver el vídeo (50 s)</a></p>

Compresor y convertidor de imágenes nativo para macOS 13 o posterior. Convierte entre JPG, PNG, WebP, HEIC, AVIF y PDF, y reduce el peso con un único control de calidad. Se usa de tres formas: desde la ventana principal, desde las Acciones rápidas de Finder y desde la barra de menús. En español e inglés, según el idioma del Mac.

**[Descargar GrosConvert para macOS](https://github.com/cayetanogros/GrosConvert/releases/latest/download/GrosConvert.dmg)** · macOS 13 o posterior, Mac con chip Apple (M1 o posterior)

## Descargar e instalar

1. Descarga [`GrosConvert.dmg`](https://github.com/cayetanogros/GrosConvert/releases/latest/download/GrosConvert.dmg): es siempre la última versión. Las anteriores están en [Releases](https://github.com/cayetanogros/GrosConvert/releases).
2. Ábrelo y arrastra GrosConvert a Aplicaciones.
3. Antes de abrirla por primera vez, quita la marca de cuarentena: ver [Si macOS no deja abrirla](#si-macos-no-deja-abrirla).

### Si macOS no deja abrirla

GrosConvert no está firmada con un certificado de Apple Developer ni notarizada por Apple. Al descargarla, el
navegador le pone la marca de cuarentena y macOS la bloquea la primera vez: avisa de que Apple no ha podido
verificarla y propone moverla a la papelera. La app no está dañada; basta con quitarle esa marca.

Después de arrastrarla a Aplicaciones y antes de abrirla, abre Terminal (Aplicaciones > Utilidades), pega
esta línea y pulsa Intro:

```sh
xattr -dr com.apple.quarantine /Applications/GrosConvert.app
```

Ya se abre con doble clic. El comando solo quita la marca a GrosConvert: no desactiva Gatekeeper ni cambia ningún
ajuste del Mac. Repítelo cada vez que descargues una versión nueva y, si guardaste la app en otra carpeta,
cambia la ruta.

Sin Terminal: intenta abrirla, cierra el aviso sin mandarla a la papelera y ve a Ajustes del Sistema >
Privacidad y seguridad > "Abrir igualmente".

## Estructura

```
project.yml                 Proyecto Xcode (XcodeGen). El .xcodeproj se genera a partir de este archivo
Packages/GrosKit/           Motor de conversión (GrosCore). No depende de la interfaz
  Sources/GrosCore/         Lectura, metadatos, codificadores, lotes y estimación
  Sources/CLodePNG/         lodepng incluido en el proyecto (PNG con paleta) + zlib del sistema
  Tests/GrosCoreTests/      Tests (Swift Testing), con imágenes generadas al vuelo
App/                        App SwiftUI/AppKit: ventana, barra de menús, ajustes, notificaciones
QuickActions/               4 extensiones de Acción rápida (con sandbox)
scripts/                    Compilación, icono, textos, firma, notarización y .dmg
docs/                       FASES.md (cómo probar cada fase), DISTRIBUCION.md y los vídeos del README
```

## Compilar y probar

| Qué | Comando |
|---|---|
| Tests del motor (funciona solo con Command Line Tools) | `./Packages/GrosKit/test.sh` |
| Comprobar que la app compila sin Xcode | `./scripts/typecheck-app.sh` |
| Compilar la app (necesita Xcode) | `./scripts/build-dev.sh` (`--run` para abrirla) |
| Abrir en Xcode | `xcodegen generate && open GrosConvert.xcodeproj` |
| Versión firmada, notarizada y en .dmg | `TEAM_ID=XXXXXXXXXX ./scripts/release.sh` |

Si cambias `project.yml`, vuelve a ejecutar `xcodegen generate`. Si añades textos a la interfaz, ejecuta `python3 scripts/sync-strings.py` (Xcode también los añade al compilar).

## Decisiones técnicas

**macOS 13 como mínimo.** Es la primera versión en la que ImageIO decodifica AVIF y la primera con `SMAppService` para abrir al iniciar sesión. Con macOS 12 harían falta un decodificador AV1 propio (dav1d) y la API antigua de inicio de sesión.

**Qué hace ImageIO y qué no.** ImageIO lee todos los formatos de entrada. Escribe JPG, PNG y HEIC, y AVIF en las versiones de macOS que lo admiten (se comprueba al arrancar con `CGImageDestinationCopyTypeIdentifiers`; en macOS 26 sí lo admite). **No escribe WebP.** Los PDF se generan con Core Graphics.

| Librería (SwiftPM) | Para qué | Licencia | Por qué |
|---|---|---|---|
| [libwebp-Xcode](https://github.com/SDWebImage/libwebp-Xcode) 1.6 | Escribir WebP y añadir EXIF/XMP/ICC (mux) | BSD-3-Clause | Es la libwebp oficial de Google empaquetada para SwiftPM y mantenida por SDWebImage |
| [libavif-Xcode](https://github.com/SDWebImage/libavif-Xcode) 1.0 + libaom 3 | Escribir AVIF cuando ImageIO no puede | BSD-2-Clause (+ licencia de patentes AOM, sin royalties) | Es la implementación de referencia de AVIF. aom es el único códec AV1 que admite este paquete en SwiftPM |
| lodepng (dentro del proyecto) | PNG con paleta y transparencia (tRNS) | zlib | ImageIO no escribe PNG indexado con alfa |

Se descartó libimagequant (el motor de pngquant) porque su licencia, GPLv3, no es compatible con una app de código cerrado. Los avisos de licencia se muestran en "Acerca de GrosConvert" (`App/Resources/Credits.html`).

**El slider en PNG.** PNG no tiene pérdida, así que el slider cambia de significado:
- **100**: sin pérdida. Se elige el tipo de color exacto más pequeño (paleta, gris, sin canal alfa...) y se comprime con zlib al nivel 9.
- **Menos de 100**: la imagen se reduce a una paleta de 256 colores o menos (median cut + k-means), con dithering Floyd-Steinberg, como hace pngquant. Desde 70 se usan 256 colores, y por debajo la paleta se reduce a la mitad cada 10 puntos.
- Si el resultado no alcanza la fidelidad mínima para esa calidad (PSNR de 20 + 0,15 × calidad dB), se guarda sin pérdida y se avisa. Para fotos en PNG es lo normal. Para gráficos, capturas y logotipos, el ahorro suele ser del 50-70 %.

**Metadatos y color.**
- La orientación EXIF se aplica a los píxeles y la etiqueta queda en 1, porque muchos visores ignoran esa etiqueta en WebP y AVIF.
- El GPS se borra siempre, tanto de EXIF como de XMP. El resto de metadatos se conserva.
- Las imágenes RGB con perfil ICC lo mantienen (Display P3, Adobe RGB...). CMYK, Lab y las imágenes sin perfil se convierten a sRGB.
- Si el formato de salida no admite transparencia (JPG), se rellena con blanco y se avisa en la fila.

**Sandbox.**
- La app principal va sin sandbox (se distribuye con Developer ID y hardened runtime) para poder escribir junto al original sin pedir permisos.
- Las Acciones rápidas son extensiones y macOS exige que tengan sandbox. Por eso no procesan nada ni leen los archivos: pasan las rutas a la app con `grosconvert://process?action=webp&path=...`, y la app las procesa con sus últimos ajustes.
- Así los ajustes solo existen en un sitio (los UserDefaults de la app) y no hacen falta App Groups ni bookmarks con ámbito de seguridad.
- Sobre el esquema de URL: cualquier app o web puede abrirlo. La app solo acepta rutas absolutas a archivos existentes (1.000 como máximo) y solo crea archivos nuevos al lado de los originales: por esta vía nunca sobrescribe, mueve ni borra nada, aunque "Sobrescribir" esté elegido en la ventana.

**Guardar y sobrescribir.**
- En la ventana, soltar archivos no guarda nada: se muestra el peso estimado y se espera al botón Procesar. La barra de menús y las Acciones rápidas procesan al momento y siempre crean una copia junto al original.
- El resultado va junto al original o a la carpeta elegida en "En otra carpeta".
- "Sobrescribir" solo sustituye los archivos que mantienen su formato. Si el formato cambia, se crea un archivo nuevo y el original se conserva. La sustitución es atómica (si falla, el original queda intacto) y no se puede deshacer. Es la opción elegida cada vez que se abre la app.

**Rendimiento y memoria.**
- Los lotes se procesan en paralelo (hasta 4 tareas) con Swift Concurrency y una "puerta" de memoria: cada tarea reserva memoria según los píxeles y el formato de salida, y el presupuesto es 1/6 de la RAM, entre 1 y 2 GB.
- Medido en Release con un Mac de 24 GB:
  - 120 fotos de 24 MP a WebP: 48 s, con un pico de memoria de ~1 GB.
  - Un JPG de 71 MB y 108 MP: se convierte a todos los formatos, con un pico de ~2 GB en WebP/PNG y de 207 MB en JPG.
- La estimación de peso codifica dos recortes de 640×640 a tamaño real y extrapola al total. En imágenes de 1,5 MP o menos codifica la imagen entera, así que la cifra es exacta. Se calcula 250 ms después del último cambio y se cancela si el slider se vuelve a mover.

## Ampliaciones previstas (fuera de la v1)

- Un formato nuevo (GIF, TIFF...): se añade un caso en `ImageFormat`, su codificador en `RasterEncoder` y, si ImageIO lo lee, ya funciona como entrada.
- Redimensionar: un paso entre `ImageLoader.load` y `RasterEncoder.encode`, más un campo en `ConversionSettings`.
- Comparar antes/después: `ConversionResult` ya deja el archivo temporal disponible antes de confirmarlo.
- Sparkle: ver `docs/DISTRIBUCION.md`.
