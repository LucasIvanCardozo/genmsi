#!/usr/bin/env bash
# The body of a release: what changed, what to download for each system, how
# to install it, what to do the first time it opens, and how to check the
# download.
#
#   scripts/release-notes.sh <tag> <files-dir> <sha256sums> <owner/repo> [previous-tag]
#
# <files-dir> holds the files of the release (the ones that `gh release
# download` brings). <sha256sums> is the file of sums of those files.
#
# The news come from `docs/releases/<tag>.md` when it exists: they are written
# by a person, for the person who installs. Without that file, the notes list
# the `feat`, `fix` and `perf` commits since the previous tag.
#
# The notes go to the standard output, in Spanish: it is what the person who
# installs the app reads.
set -euo pipefail

if [ "$#" -lt 4 ] || [ "$#" -gt 5 ]; then
  echo "uso: $0 <tag> <files-dir> <sha256sums> <owner/repo> [previous-tag]" >&2
  exit 2
fi

tag="$1"
dir="$2"
sums="$3"
repo="$4"
prev="${5:-}"
version="${tag#v}"
root="$(cd "$(dirname "$0")/.." && pwd)"

[ -d "$dir" ] || { echo "no existe la carpeta de los archivos: $dir" >&2; exit 1; }
[ -f "$sums" ] || { echo "no existe el archivo de las sumas: $sums" >&2; exit 1; }

# The previous tag, when nobody passes it: the last tag before this one.
if [ -z "$prev" ]; then
  prev="$(git -C "$root" describe --tags --abbrev=0 "$tag^" 2>/dev/null || true)"
fi

url="https://github.com/$repo/releases/download/$tag"

size() {
  local bytes
  bytes="$(wc -c < "$1" | tr -d ' ')"
  LC_ALL=C awk -v b="$bytes" 'BEGIN {
    if (b >= 1000000) printf "%.1f MB\n", b / 1000000
    else if (b >= 1000) printf "%.0f kB\n", b / 1000
    else printf "%d B\n", b
  }'
}

link() { printf '[`%s`](%s/%s)' "$1" "$url" "$1"; }

# The place of a file in its table: the common package first, the portable
# one last. The order of the names alone would put the `.rpm` of ARM before
# the `.deb` of x86_64.
rank() {
  case "$1" in
    *-setup.exe) echo 1 ;; *.msi) echo 2 ;;
    *.dmg) echo 1 ;; *.app.tar.gz) echo 2 ;;
    *_amd64.deb) echo 10 ;; *_arm64.deb) echo 11 ;;
    *.x86_64.rpm) echo 20 ;; *.aarch64.rpm) echo 21 ;;
    *.pkg.tar.zst) echo 30 ;;
    *.flatpak) echo 40 ;; *.flatpakref) echo 41 ;;
    *.AppImage) echo 50 ;; *.tar.gz) echo 60 ;;
    PKGBUILD) echo 1 ;; SRCINFO) echo 2 ;;
    *) echo 99 ;;
  esac
}

# The files, by kind. Every file falls in exactly one list.
windows=() macos=() linux=() packagers=() others=()
while IFS= read -r f; do
  name="$(basename "$f")"
  case "$name" in
    SHA256SUMS) ;;
    *-setup.exe | *.msi) windows+=("$name") ;;
    *.dmg | *.app.tar.gz) macos+=("$name") ;;
    *.deb | *.rpm | *.pkg.tar.zst | *.flatpak | *.flatpakref | *.AppImage | *.tar.gz) linux+=("$name") ;;
    PKGBUILD | SRCINFO) packagers+=("$name") ;;
    *) others+=("$name") ;;
  esac
done < <(find "$dir" -maxdepth 1 -type f | while IFS= read -r f; do
  printf '%s\t%s\n' "$(rank "$(basename "$f")")" "$f"
done | LC_ALL=C sort -t "$(printf '\t')" -k1,1n -k2,2 | cut -f2-)

# The row of a file: the system, the link, the size and how it is installed.
row() {
  local name="$1" system install
  case "$name" in
    *-setup.exe) system="Windows 10/11 (x64) — **recomendado**"; install="Abrirlo y seguir el asistente." ;;
    *.msi) system="Windows 10/11 (x64), para instalar en varias máquinas"; install="Abrirlo, o distribuirlo con una política del sistema." ;;
    *.dmg) system="macOS (Intel y Apple Silicon)"; install="Abrir la imagen y arrastrar GenMSI a «Aplicaciones»." ;;
    *.app.tar.gz) system="macOS, sin instalar"; install="Descomprimirlo y abrir \`GenMSI.app\`." ;;
    *_amd64.deb) system="Debian, Ubuntu, Mint (x86_64)"; install="\`sudo apt install ./$name\`" ;;
    *_arm64.deb) system="Debian, Ubuntu (ARM64)"; install="\`sudo apt install ./$name\`" ;;
    *.x86_64.rpm) system="Fedora, openSUSE (x86_64)"; install="\`sudo dnf install ./$name\`" ;;
    *.aarch64.rpm) system="Fedora, openSUSE (ARM64)"; install="\`sudo dnf install ./$name\`" ;;
    *.pkg.tar.zst) system="Arch, CachyOS, Manjaro (x86_64)"; install="\`sudo pacman -U $name\`" ;;
    *.flatpak) system="Cualquier distribución con Flatpak"; install="\`flatpak install --user --bundle ./$name\`" ;;
    *.flatpakref) system="Cualquier distribución con Flatpak"; install="\`flatpak install --from $name\`" ;;
    *.AppImage) system="Cualquier distribución (x86_64)"; install="\`chmod +x $name\` y abrirlo." ;;
    *.tar.gz) system="Linux x86_64, portable (sin instalar)"; install="Descomprimirlo y correr \`./genmsi-app-desktop\`." ;;
    *) system="—"; install="—" ;;
  esac
  printf '| %s | %s | %s | %s |\n' "$system" "$(link "$name")" "$(size "$dir/$name")" "$install"
}

table() {
  echo "| Sistema | Archivo | Tamaño | Cómo se instala |"
  echo "|---|---|---|---|"
  local name
  for name in "$@"; do row "$name"; done
  echo
}

echo "**GenMSI $version** — simulador de eventos discretos al estilo GPSS: se dibuja un"
echo "modelo de colas, se corre y se leen el informe y los gráficos de la corrida."
echo

echo "## Novedades"
echo
if [ -f "$root/docs/releases/$tag.md" ]; then
  cat "$root/docs/releases/$tag.md"
  echo
else
  range="$tag"
  [ -n "$prev" ] && range="$prev..$tag"
  # A range git does not know (a tag that is not here) must not read as a
  # version without changes.
  if ! subjects="$(git -C "$root" log --no-merges --format='%s' "$range" 2>/dev/null)"; then
    echo "La lista de los cambios no se pudo armar: el historial no tiene \`$tag\`." >&2
    subjects=""
    unknown=1
  fi
  changes="$(printf '%s\n' "$subjects" \
    | grep -E '^(feat|fix|perf)(\([^)]*\))?!?: ' \
    | sed -E 's/^(feat|fix|perf)(\([^)]*\))?!?: /- /' || true)"
  if [ -n "$changes" ]; then
    echo "$changes"
  elif [ "${unknown:-0}" = 1 ]; then
    echo "Los cambios de esta versión están en el historial del repositorio."
  else
    echo "Esta versión no trae cambios de funcionamiento: son arreglos internos."
  fi
  echo
fi
if [ -n "$prev" ]; then
  echo "Todos los cambios: [\`$prev...$tag\`](https://github.com/$repo/compare/$prev...$tag)."
  echo
fi

echo "## Descargas"
echo
echo "Todos los archivos son de la misma versión. Basta con **uno**: el de tu sistema."
echo
if [ "${#windows[@]}" -gt 0 ]; then echo "### Windows"; echo; table "${windows[@]}"; fi
if [ "${#macos[@]}" -gt 0 ]; then echo "### macOS"; echo; table "${macos[@]}"; fi
if [ "${#linux[@]}" -gt 0 ]; then echo "### Linux"; echo; table "${linux[@]}"; fi
if [ "${#others[@]}" -gt 0 ]; then echo "### Otros archivos"; echo; table "${others[@]}"; fi

echo "## La primera vez que se abre"
echo
echo "Los instaladores no están firmados con un certificado de Apple ni de Microsoft,"
echo "así que el sistema avisa la primera vez:"
echo
echo "- **Windows**: SmartScreen muestra «Windows protegió su PC». Se sigue con"
echo "  «Más información» → «Ejecutar de todas formas»."
echo "- **macOS**: si dice que GenMSI «está dañado» o que «no se puede abrir», se"
echo "  quita la cuarentena de la descarga y se abre de nuevo:"
echo
echo '  ```sh'
echo '  xattr -dr com.apple.quarantine /Applications/GenMSI.app'
echo '  ```'
echo
echo "- **Linux**: la aplicación usa el WebKitGTK del sistema (GTK 3 y WebKitGTK 4.1)."
echo "  Los paquetes \`.deb\`, \`.rpm\` y de pacman lo instalan solos; para la versión"
echo "  portable, en Debian y Ubuntu: \`sudo apt install libwebkit2gtk-4.1-0\`."
echo

if [ "${#packagers[@]}" -gt 0 ]; then
  echo "## Para empaquetadores"
  echo
  for name in "${packagers[@]}"; do
    case "$name" in
      PKGBUILD) echo "- $(link "$name"): el PKGBUILD del paquete de pacman, con la suma real de la fuente (el que se sube a la AUR)." ;;
      SRCINFO) echo "- $(link "$name"): el \`.SRCINFO\` de ese paquete. Se renombra a \`.SRCINFO\` antes de subirlo a la AUR." ;;
    esac
  done
  echo
fi

echo "## Verificar la descarga"
echo
echo "[\`SHA256SUMS\`]($url/SHA256SUMS) tiene la suma SHA256 de cada archivo. Con el"
echo "archivo descargado en la misma carpeta:"
echo
echo '```sh'
echo 'sha256sum -c SHA256SUMS --ignore-missing'
echo '```'
echo
echo "En Windows, la suma de un archivo se calcula con PowerShell y se compara con la"
echo "de la lista:"
echo
echo '```powershell'
echo "Get-FileHash .\\GenMSI_${version}_x64-setup.exe -Algorithm SHA256"
echo '```'
echo
echo "<details><summary>Las sumas</summary>"
echo
echo '```text'
sed -E 's#  \./#  #' "$sums"
echo '```'
echo
echo "</details>"
