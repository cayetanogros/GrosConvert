Quiero que construyas una app nativa para macOS llamada [NOMBRE]: un compresor y convertidor de imágenes en uno. Antes de escribir código, presenta un plan por fases con la arquitectura, las dependencias y los riesgos técnicos, y espera a que lo apruebe.

## Objetivo
Tengo una imagen (p. ej. foto.jpg) y en un solo paso puedo:
1. Convertirla a otro formato (PNG, WebP, HEIC, AVIF, PDF…).
2. Reducir su peso con la menor pérdida de calidad visible posible.
Las dos cosas pueden ir juntas (JPG → WebP comprimido) o por separado (solo comprimir y mantener el formato).

## Stack
- Swift + SwiftUI. Versión mínima de macOS: elige la más baja que permita lo de abajo sin complicarse (orientativo: macOS 13+) y justifica la elección.
- Usa ImageIO/Core Graphics siempre que el sistema lo permita.
- Comprueba qué formatos codifica ImageIO de forma nativa y cuáles solo decodifica. WebP (y probablemente AVIF) no se pueden escribir de forma nativa: integra librerías vía Swift Package Manager (libwebp, libavif o equivalentes mantenidos) y explícame por qué elegiste cada una y qué licencia tiene.
- Nada de Electron ni dependencias web.

## Formatos
Entrada: JPG, PNG, WebP, HEIC, AVIF, PDF.
Salida: JPG, PNG, WebP, HEIC, AVIF, PDF.
- Imagen a PDF: varias imágenes seleccionadas se combinan en un único PDF, en orden y con una página por imagen.
- PDF a imagen: cada página se exporta como una imagen independiente.
- Opción "mantener formato": solo comprime.
- Conserva la transparencia cuando el formato de destino la admita. Si no la admite (p. ej. a JPG), rellena con blanco y avísalo.
- Conserva el perfil de color (convierte a sRGB si hace falta) y la orientación EXIF.
- Elimina siempre los datos GPS. El resto de metadatos se mantiene.

## Compresión
- Un único control: un slider de calidad (0–100) con un valor por defecto razonable por formato (p. ej. 80).
- Muestra en tiempo real el peso estimado del resultado frente al original, en KB/MB y en %. Calcula la estimación en segundo plano con debounce para que la interfaz no se bloquee.
- PNG: al ser sin pérdida, el slider controla el nivel de optimización/cuantización. Explícame qué hace en este caso.
- Si el resultado pesa más que el original, avisa y deja elegir entre conservar el original o guardar igualmente.

## Formas de uso (las tres en la v1)
1. Ventana principal con zona de arrastrar y soltar: admite varios archivos a la vez (lote), muestra una lista con miniatura, nombre, peso original, peso final y estado, y tiene un selector de formato de salida, el slider y un botón Procesar.
2. Acción rápida de Finder (Quick Action): clic derecho sobre una o varias imágenes, con al menos las opciones "Comprimir" y "Convertir a WebP / JPG / PNG". Usa los últimos ajustes de calidad guardados.
3. Icono en la barra de menús: se pueden soltar archivos encima y se procesan con los últimos ajustes. Al pulsarlo se abre un mini panel con el formato, el slider y el acceso a la ventana principal. La app debe poder funcionar solo desde la barra de menús (opción para ocultar el icono del Dock).

## Salida
- Siempre en la misma carpeta que el original, con sufijo: foto.jpg → foto-min.webp. Sufijo configurable en Ajustes.
- Nunca sobrescribe. Si el nombre ya existe, añade numeración (foto-min-2.webp).
- Al terminar: notificación del sistema con el ahorro total, y opción "Mostrar en Finder".

## Rendimiento
- Procesamiento concurrente en lote (Swift Concurrency), sin bloquear la interfaz y con progreso por archivo.
- Debe aguantar lotes de más de 100 fotos y archivos de más de 50 MB sin dispararse en memoria.
- Los errores de un archivo no detienen el lote. Se muestra el motivo en su fila.

## Distribución
La app se va a descargar desde mi web (no App Store), así que:
- Firmada con Developer ID y notarizada. Dame los pasos y un script para firmar, notarizar y empaquetar un .dmg.
- Valora si la app principal debe ir sin sandbox para poder escribir junto al original sin pedir permisos. Las extensiones de Finder suelen exigir sandbox: resuelve cómo comparten ajustes y cómo escriben en la carpeta del archivo, y explícame la solución.
- Ten en cuenta Sparkle para actualizaciones automáticas en una fase posterior. No lo implementes ahora.

## Interfaz
- Estética nativa de macOS (materiales, SF Symbols, modo claro/oscuro), minimalista, que no parezca una app genérica de conversión.
- Interfaz en castellano, con los textos en archivos de localización para poder añadir inglés más adelante.
- Ajustes: sufijo, formato por defecto, calidad por defecto, ocultar del Dock, abrir al iniciar sesión.

## Fuera de alcance en la v1
Redimensionar, comparar antes/después, editar metadatos (salvo quitar el GPS), renombrado en lote, SVG, GIF y TIFF. Deja la arquitectura preparada para añadirlos.

## Forma de trabajar
- Estructura el proyecto con un módulo de procesamiento independiente de la interfaz, para que lo reutilicen la app, la Quick Action y la barra de menús.
- Tests unitarios del motor de conversión con imágenes de prueba de cada formato.
- Al final de cada fase, dime cómo probarla y qué queda pendiente.