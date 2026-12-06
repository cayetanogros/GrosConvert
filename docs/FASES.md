# Fases de la v1: cómo probar cada una y qué queda pendiente

Estado de cada fase: compilada, probada por Claude y lo que tienes que comprobar tú.

## Fase 1. Motor de conversión (GrosCore)

**Qué incluye.**
- Lectura de JPG, PNG, WebP, HEIC, AVIF y PDF.
- Escritura en los 6 formatos.
- Imágenes a un único PDF, y páginas de PDF a imágenes.
- Recompresión de PDF.
- Orientación EXIF, borrado de GPS, perfiles de color y transparencia.
- Nombres de salida sin sobrescribir.
- Detección de "pesa más que el original".
- Lotes concurrentes con límite de memoria.
- Estimación de peso.

**Cómo probarla.**
```
./Packages/GrosKit/test.sh
```
Son 27 tests (50 casos) y todos pasan. Cubren:
- las 25 combinaciones entre formatos de imagen;
- el GPS;
- la orientación;
- la transparencia;
- el perfil P3;
- la numeración;
- el sufijo;
- los PDF (unir, separar y comprimir);
- que a menor calidad salga un archivo menor;
- la detección de "pesa más";
- que los errores no paren el lote;
- el camino de libavif;
- una imagen de 24 MP;
- la estimación;
- los ajustes guardados (slider y compatibilidad con versiones anteriores).

**Pendiente o limitaciones.**
- Los PNG de 16 bits y las imágenes HDR se pasan a 8 bits, incluso con calidad 100.
- Los WebP, HEIC y GIF animados o con secuencia solo conservan el primer fotograma.
- Al recomprimir un PDF se mantienen el texto y los vectores, pero se pierden los enlaces, las anotaciones, los formularios y el índice. Las páginas de PDF se convierten a imagen a 144 ppp.
- En las versiones de macOS en las que ImageIO no escribe AVIF, se usa libaom. En este paquete libaom va sin optimizaciones SIMD, así que es más lento (1-3 s por foto de 24 MP).
- La estimación no se muestra al recomprimir un PDF de más de 30 MB, porque habría que procesarlo entero en cada cambio del slider.

## Fase 2. Ventana principal

**Qué incluye.**
- Zona de arrastrar y soltar que admite archivos y carpetas.
- Lista con miniatura, nombre, peso original, peso final (estimado antes de procesar y real después) y estado.
- Selector de formato, slider de calidad con una pista para PNG/PDF, total estimado con su %, y botón Procesar (también con la tecla Intro).
- En las filas cuyo resultado pesa más que el original: botones "Conservar original" y "Guardar igualmente".
- Menú contextual de cada fila: Mostrar en Finder y Quitar.
- Al terminar: notificación con el ahorro total y la acción "Mostrar en Finder".

**Probado por Claude.**
- La app se compiló sin Xcode y se capturó la ventana real, fuera de pantalla, en modo claro y oscuro, con filas en todos los estados.
- El estimador dio 23,9 MB a ≈ 3,6 MB para 3 fotos en WebP.

**Cómo probarla tú.**
1. `./scripts/build-dev.sh --run` (o el botón Run de Xcode).
2. Arrastra varias fotos y un PNG con transparencia. Mueve el slider y comprueba que el total estimado cambia sin bloquear la ventana.
3. Elige WebP y pulsa Procesar. Deben aparecer `foto-min.webp` junto a cada original, una notificación con el ahorro y, al pulsar "Mostrar en Finder", Finder con los archivos seleccionados.
4. Vuelve a procesar lo mismo: ahora deben crearse `foto-min-2.webp` (nunca se sobrescribe).
5. Elige JPG con el PNG transparente: la fila debe mostrar un aviso amarillo (transparencia rellenada con blanco).
6. Elige PNG con calidad 100 sobre un JPG: debe salir "Pesa más que el original" con los dos botones.
7. Elige PDF con 3 imágenes: debe salir un único PDF de 3 páginas, en el orden de la lista.

## Fase 3. Barra de menús y Ajustes

**Qué incluye.**
- Icono en la barra de menús. Al soltar archivos encima se procesan con los últimos ajustes y el icono gira mientras trabaja.
- Al pulsar el icono se abre un panel con el formato, el slider, Abrir ventana principal, Ajustes y Salir.
- Ajustes:
  - sufijo;
  - formato por defecto;
  - calidad por defecto de cada formato y de "solo comprimir", con un botón para restablecer;
  - ocultar el icono del Dock;
  - abrir al iniciar sesión;
  - acceso directo a las Extensiones de Ajustes del Sistema.
- Si se abre al iniciar sesión, la app arranca en silencio (solo en la barra de menús).

**Probado por Claude.** El panel de la barra de menús se capturó en modo claro y oscuro. El contenido de Ajustes no se puede capturar fuera de pantalla: revísalo tú.

**Cómo probarla tú.**
1. Arrastra una foto al icono de la barra de menús. Se procesa sin abrir la ventana y llega una notificación.
2. Pulsa el icono, cambia a AVIF y baja la calidad. Suelta otra foto y comprueba que sale en `.avif`.
3. En Ajustes (Cmd+,), activa "Ocultar el icono del Dock". El icono del Dock desaparece y la app sigue en la barra de menús.
4. Activa "Abrir al iniciar sesión". Debe aparecer en Ajustes del Sistema > General > Ítems de inicio.
5. Cambia el sufijo a `_web` y procesa: debe salir `foto_web.webp`.

## Fase 4. Acciones rápidas de Finder

**Qué incluye.** 4 extensiones: "Comprimir", "Convertir a WebP", "Convertir a JPG" y "Convertir a PNG". Pasan los archivos a la app, que los procesa con la calidad guardada.

**Probado por Claude.**
- Las 4 extensiones se compilaron, se firmaron con sandbox y macOS las registró (`pluginkit`).
- El camino extensión a app (`grosconvert://process?action=webp&path=...`) convirtió dos archivos reales a WebP, sin abrir ventanas.
- Lo que no se ha podido probar es el clic derecho en Finder, porque requiere interacción.

**Cómo probarla tú.**
1. Compila y abre la app una vez (eso registra las extensiones).
2. En Finder, haz clic derecho sobre una o varias imágenes > Acciones rápidas. Deben aparecer las 4 opciones. Si no salen, actívalas en Ajustes del Sistema > General > Ítems de inicio y extensiones > Finder (macOS 15 o posterior) o en Privacidad y seguridad > Extensiones > Finder (macOS 13-14). También puedes ir desde el botón en Ajustes de GrosConvert. Si siguen sin salir, ejecuta `killall Finder`.
3. Elige "Convertir a WebP": deben aparecer los `-min.webp` junto a los originales y una notificación.
4. Las mismas acciones aparecen en el panel de vista previa de Finder.

**Pendiente.** Si un resultado pesa más que el original, el archivo queda pendiente de decisión en la ventana y la notificación lo indica; al pulsarla se abre la ventana.

## Fase 5. Distribución

**Qué incluye.**
- `scripts/release.sh`: archiva, firma con Developer ID, verifica que las extensiones tienen sandbox, notariza y grapa primero la app y luego el .dmg firmado, y termina con una comprobación de Gatekeeper.
- `scripts/ExportOptions.plist` y la guía `docs/DISTRIBUCION.md`.
- El plan de Sparkle (sin implementar).

**Cómo probarla.** Necesita tu cuenta del Apple Developer Program: sigue `docs/DISTRIBUCION.md`. Para descartar errores de sintaxis se ejecutó `bash -n scripts/release.sh`.

**Pendiente.**
- Ejecutar el script con tu Team ID: no se ha podido probar sin certificado.
- Sparkle, en una fase posterior.

## Pendientes generales

- **Xcode**: el proyecto se generó con XcodeGen pero aún no se ha compilado con xcodebuild porque Xcode no estaba instalado. Lo que sí funciona: el motor y sus tests compilan, la app y las extensiones compilan con el SDK, y una build hecha a mano corrió en este Mac. Lo que falta: el catálogo de assets (actool) y el String Catalog los compila Xcode.
- **Inglés**: añadir `en` en el String Catalog (`App/Resources/Localizable.xcstrings`) desde Xcode. Todos los textos ya pasan por localización.
- **Estimación en lotes enormes**: con cientos de archivos pendientes, la primera estimación tarda porque decodifica cada archivo una vez (con 3 en paralelo). Después se reutilizan los recortes de los últimos 48 archivos.
