# TomeZip

**TomeZip** es un gestor y compresor de archivos nativo para **macOS** desarrollado en **Swift** y **SwiftUI**, con una interfaz clásica limpia (temas **Claro / Oscuro**), extracción directa, soporte completo para contenedores **RAR** (incluidos multi-volumen `.part1.rar`/`.part2.rar` y `.r00`), **ZIP**, **7Z**, **TAR.XZ**, **TAR.ZST**, **DMG** e **ISO**, además de protecciones integradas contra ataques **Zip-Slip** y bombas de descompresión.

Incluye tanto la aplicación de escritorio (**`TomeZip.app`**) como la herramienta de línea de comandos (**`tomezip`**).

---

## Características Principales

- **Interfaz Clásica Nativa para macOS**:
  - Conmutador instantáneo de tema **Claro / Oscuro**.
  - Navegación por teclado con flechas **↑ / ↓** y doble clic.
  - Ordenación clicable por **Nombre** y **Fecha** (ascendente / descendente).
  - Extracción directa desde el listado de archivos sin necesidad de abrir el contenedor primero.
- **Soporte Multi-Formato y Multi-Volumen**:
  - **Lectura y Extracción**: `.rar` (RAR1–RAR5, multi-volumen `.part1.rar`/`.part2.rar`, `.r00`/`.r01`), `.zip`, `.7z`, `.tar.xz`, `.tar.gz`, `.tar.bz2`, `.tar.zst`, `.tar`, `.dmg`, `.iso`, `.gz` y volúmenes divididos (`.part001`, `.001`).
  - **Creación Nativa**: `.zip`, `.7z`, `.tar.xz`, `.tar.zst`, `.tar.gz`, `.tar.bz2`, `.tar`, `.dmg` con niveles de compresión `0` (*Store*) a `9` (*El mejor*), cifrado con contraseña, comentarios ZIP EOCDR y partición/unión de volúmenes.
- **Integridad y Seguridad al Extraer**:
  - Verificación de CRC32 / SHA-256 (`Test`), reparación de archivos dañados (`Repair`) y registros de recuperación (`.macrar-rev.json`).
  - Contención de extracción (`SafeOutputTree`), bloqueo de rutas *Zip-Slip* (`../` y rutas absolutas), detección de colisiones de mayúsculas/minúsculas en APFS y presupuesto contra bombas de descompresión (`500x` / piso `256 MB`).
- **Asistente y Benchmark Multihilo**:
  - Asistente guiado de 3 modos y benchmark de compresión/descompresión en KB/s y MB/s con diccionario configurable (`4 MB` a `64 MB`).

---

## Instalación

### Desde GitHub Releases (Recomendado)
Descarga `TomeZip-vX.Y.Z-macOS-arm64.dmg` o `.zip` desde la sección **Releases** y arrastra `TomeZip.app` a `/Applications`.

> Para descompresión completa de archivos `.rar` comprimidos en macOS, instala `unar` con Homebrew:
> ```bash
> brew install unar
> ```

### Compilar desde Código Fuente

```bash
git clone https://github.com/jsuhula/TomeZip.git
cd TomeZip
brew install unar
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open TomeZip.app
```

---

## Uso desde la Terminal (`tomezip` CLI)

```bash
# Inspeccionar contenido, CRC32 y ratio de compresión
.build/release/tomezip inspect archivo.zip

# Crear un archivo comprimido con nivel máximo (9) y comentario
.build/release/tomezip create backup.zip ./Documentos --level 9 --comment "Respaldo"

# Extraer conservando estructura de carpetas (modo 'x')
.build/release/tomezip x backup.zip ./Destino

# Probar integridad CRC32/SHA-256
.build/release/tomezip test backup.zip

# Reparar un archivo con directorio central dañado
.build/release/tomezip repair danado.zip reparado.zip

# Dividir y unir volúmenes (.part001, .part002...)
.build/release/tomezip split backup.zip --size-mb 10
.build/release/tomezip join backup.zip.part001 backup_unido.zip

# Ejecutar benchmark de velocidad y hardware
.build/release/tomezip benchmark --dict 16

# Ejecutar suite de autovalidación (8 pruebas)
.build/release/tomezip selftest
```

---

## Releases Automáticos (GitHub Actions)

Cada vez que publiques un tag semántico (`v1.0.0`, `v1.1.0`, etc.), el workflow [.github/workflows/release-macos.yml](.github/workflows/release-macos.yml) compila `TomeZip.app` en un runner `macos-15`, ejecuta `tomezip selftest`, empaqueta `.dmg`, `.zip` y `SHA256SUMS.txt` y crea el GitHub Release automáticamente:

```bash
git tag v1.0.0
git push origin v1.0.0
```

---

## Licencia

Distribuido bajo licencia **Apache 2.0**. Consulta el archivo [LICENSE](LICENSE) para más información.
