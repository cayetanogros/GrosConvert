# Distribución fuera de la App Store

GrosConvert se descarga desde tu web, así que va firmado con **Developer ID** y **notarizado** por Apple. Sin eso, Gatekeeper bloquea la app al abrirla.

## Lo que necesitas una sola vez

1. **Apple Developer Program** (99 USD/año) en developer.apple.com/programs.
2. **Team ID**: developer.apple.com/account > Membership details. Son 10 caracteres, por ejemplo `ABCDE12345`.
3. **Certificado "Developer ID Application"** en tu llavero: en Xcode, ve a Settings > Accounts, añade tu Apple ID, pulsa Manage Certificates > + > Developer ID Application. Para comprobar que está:
   ```
   security find-identity -v -p codesigning
   ```
   Debe aparecer una línea con `Developer ID Application: Tu Nombre (ABCDE12345)`.
4. **Contraseña de aplicación** para notarizar: account.apple.com > Inicio de sesión y seguridad > Contraseñas de apps > generar una.
5. **Guardar las credenciales en el llavero**. Las escribes tú en tu Terminal, así no quedan en ningún script:
   ```
   xcrun notarytool store-credentials grosconvert-notary \
     --apple-id TU_APPLE_ID --team-id ABCDE12345 --password CONTRASEÑA_DE_APP
   ```

## Cada versión

1. Sube `MARKETING_VERSION` (y `CURRENT_PROJECT_VERSION`) en `project.yml`.
2. Ejecuta:
   ```
   TEAM_ID=ABCDE12345 ./scripts/release.sh
   ```
3. El resultado queda en `dist/GrosConvert-<versión>.dmg`, firmado, notarizado y grapado. Ya se puede subir a la web. El script deja también una copia con nombre fijo, `dist/GrosConvert.dmg`: súbela a cada release de GitHub junto a la otra, porque el enlace de descarga del README (`releases/latest/download/GrosConvert.dmg`) depende de ella.

Qué hace el script:
1. `xcodegen generate` y `xcodebuild archive` en Release, con hardened runtime, la identidad Developer ID y sello de tiempo.
2. `xcodebuild -exportArchive` con el método `developer-id`.
3. `codesign --verify --deep --strict`, y comprueba que las 4 extensiones llevan sandbox.
4. Notariza la app (en zip) y la grapa (`stapler`), para que funcione aunque se copie fuera del .dmg y sin conexión.
5. Crea el .dmg con la app y un acceso directo a Aplicaciones, lo firma, lo notariza y lo grapa.
6. Comprueba con `spctl` que Gatekeeper acepta la app y el .dmg.

Si algo falla, el registro completo queda en `build/release/*.log`. Para ver por qué Apple rechazó la notarización:
```
xcrun notarytool log <submission-id> --keychain-profile grosconvert-notary
```

## Sandbox: por qué la app va sin él y las extensiones con él

- **App principal sin sandbox.** Con Developer ID no es obligatorio. Así la app escribe `foto-min.webp` junto a `foto.jpg` en cualquier carpeta sin pedir permisos. Con sandbox solo podría escribir donde el usuario hubiera elegido archivos de forma explícita, y no en la carpeta de al lado. La notarización exige hardened runtime, y ya está activado.
- **Acciones rápidas con sandbox.** macOS no carga extensiones sin sandbox. Por eso las extensiones no tocan los archivos: leen las rutas que les da Finder y abren `grosconvert://process?action=...&path=...`. La app principal, que no tiene sandbox, hace el trabajo con sus últimos ajustes.
  - **Ajustes compartidos**: no hace falta compartirlos. Solo los lee la app (en sus UserDefaults), así que no se necesita App Group ni perfil de aprovisionamiento.
  - **Escritura junto al original**: la hace la app, que puede escribir en cualquier carpeta.
  - **Contrapartida**: usar una Acción rápida abre la app si no estaba abierta, en segundo plano y sin ventana.

## Sparkle (fase posterior, sin implementar)

Plan para las actualizaciones automáticas:
1. Añadir el paquete `https://github.com/sparkle-project/Sparkle` (2.x) en `project.yml` y crear un `SPUStandardUpdaterController` en `AppDelegate`, con la opción "Buscar actualizaciones…" en el menú de la app y en el panel de la barra de menús.
2. Generar las claves EdDSA con `generate_keys` de Sparkle. La clave privada va al llavero y la pública a `SUPublicEDKey` en el Info.plist (propiedades de `project.yml`).
3. Añadir `SUFeedURL` con la URL del appcast en tu web (por ejemplo `https://tuweb/grosconvert/appcast.xml`).
4. Al final de `release.sh`, ejecutar `generate_appcast` sobre la carpeta de los .dmg y subir el .dmg y `appcast.xml`.
5. Como la app no tiene sandbox, no hacen falta los servicios XPC de Sparkle para sandbox. Las extensiones se actualizan con la app.
