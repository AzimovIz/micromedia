#!/usr/bin/env bash
# Сборка самодостаточной libmpv-2.dll для MicroMedia (Windows x86_64),
# кросс-компиляцией mingw-w64 на Linux.
#
# Запускается ВНУТРИ контейнера debian:trixie-slim:
#   docker run --rm -v "$PWD:/work" -w /work debian:trixie-slim \
#       bash ci/libmpv/build-windows.sh /work/out-win
#
# Все зависимости вшиваются статически (включая libgcc/libstdc++/winpthread);
# DLL импортирует только системные библиотеки Windows.
# Лицензия результата: LGPL-2.1-or-later (mpv -Dgpl=false, ffmpeg без --enable-gpl).
set -euo pipefail

OUT="${1:-/work/out-win}"
JOBS="${JOBS:-$(nproc)}"
HOST=x86_64-w64-mingw32

# shellcheck source=versions.sh
source "$(dirname "$0")/versions.sh"
PREFIX=/tmp/mm-prefix-win
mkdir -p "$PREFIX/lib/pkgconfig" "$OUT"

# ---- Инструменты ---------------------------------------------------------------
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends \
    gcc-mingw-w64-x86-64-posix g++-mingw-w64-x86-64-posix binutils-mingw-w64-x86-64 \
    mingw-w64-x86-64-dev nasm meson ninja-build pkgconf python3-jinja2 \
    gcc libc6-dev git make ca-certificates >/dev/null   # gcc — для генераторов fribidi

CC="$HOST-gcc-posix"
CXX="$HOST-g++-posix"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"   # только наши .pc, без системных
export PKG_CONFIG_PATH=""

CROSS="$PREFIX/cross.ini"
cat > "$CROSS" <<CROSSEOF
[binaries]
c = '$CC'
cpp = '$CXX'
ar = '$HOST-ar'
strip = '$HOST-strip'
windres = '$HOST-windres'
nm = '$HOST-nm'
dlltool = '$HOST-dlltool'
pkg-config = 'pkg-config'

[host_machine]
system = 'windows'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'
CROSSEOF

MESON_STATIC=(--cross-file "$CROSS" --prefix "$PREFIX" --libdir lib
              --buildtype release --default-library static)

# ---- Исходники -----------------------------------------------------------------
fetch_all

# ---- Зависимости (статически) --------------------------------------------------
(cd "$SRC/zlib" && make -f win32/Makefile.gcc -j"$JOBS" PREFIX="$HOST-" CC="$CC" libz.a \
    && install -Dm644 libz.a "$PREFIX/lib/libz.a" \
    && install -Dm644 zlib.h "$PREFIX/include/zlib.h" \
    && install -Dm644 zconf.h "$PREFIX/include/zconf.h") >/dev/null
cat > "$PREFIX/lib/pkgconfig/zlib.pc" <<PCEOF
prefix=$PREFIX
Name: zlib
Description: zlib
Version: ${ZLIB_VER#v}
Libs: -L\${prefix}/lib -lz
Cflags: -I\${prefix}/include
PCEOF

meson_build() { # meson_build <dir> [опции...]
    local dir=$1; shift
    # Отметка готовности — повторный запуск в том же контейнере (отладка)
    # не пересобирает уже установленное.
    [ -f "$SRC/$dir/build-win/.mm-done" ] && return
    rm -rf "$SRC/$dir/build-win"
    meson setup "$SRC/$dir/build-win" "$SRC/$dir" "${MESON_STATIC[@]}" "$@"
    ninja -C "$SRC/$dir/build-win" -j"$JOBS"
    ninja -C "$SRC/$dir/build-win" install
    touch "$SRC/$dir/build-win/.mm-done"
}

meson_build dav1d -Denable_tools=false -Denable_tests=false -Denable_examples=false
meson_build freetype -Dharfbuzz=disabled -Dpng=disabled -Dbzip2=disabled \
    -Dbrotli=disabled -Dzlib=disabled
meson_build fribidi -Ddocs=false -Dtests=false -Dbin=false
meson_build harfbuzz -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled \
    -Dcairo=disabled -Dicu=disabled -Dtests=disabled -Ddocs=disabled \
    -Dutilities=disabled -Dintrospection=disabled
# Шрифты на Windows — через DirectWrite (системный dwrite.dll), без fontconfig.
meson_build libass -Dfontconfig=disabled -Ddirectwrite=enabled -Dasm=enabled \
    -Dtest=disabled -Dprofile=disabled -Dfuzz=disabled
meson_build placebo -Dvulkan=disabled -Dopengl=enabled -Dd3d11=disabled \
    -Dglslang=disabled -Dshaderc=disabled -Dlcms=disabled -Ddovi=disabled \
    -Dlibdovi=disabled -Dunwind=disabled -Dxxhash=disabled \
    -Ddemos=false -Dtests=false

# C++-части libplacebo/harfbuzz: см. комментарий в build-linux.sh.
for pc in libplacebo harfbuzz; do
    grep -q -- '-lstdc++' "$PREFIX/lib/pkgconfig/$pc.pc" ||
    sed -i 's/^Libs: \(.*\)$/Libs: \1 -lstdc++/' "$PREFIX/lib/pkgconfig/$pc.pc"
done

# FFmpeg: LGPL. --disable-autodetect выключает и потоки — нужен --enable-w32threads.
# Аппаратного декода нет: в mpv d3d-hwaccel не собирается с заголовками mingw,
# а прямой D3D11<->GL интероп и так давал зелёные артефакты (по умолчанию hwdec=no).
[ -f "$SRC/ffmpeg/.mm-done-win" ] ||
(cd "$SRC/ffmpeg" && ./configure --prefix="$PREFIX" --libdir="$PREFIX/lib" \
    --target-os=mingw32 --arch=x86_64 --cross-prefix="$HOST-" --enable-cross-compile \
    --cc="$CC" --cxx="$CXX" --pkg-config=pkg-config --pkg-config-flags=--static \
    --enable-static --disable-shared \
    --disable-programs --disable-doc --disable-debug \
    --disable-autodetect --disable-network --disable-devices --disable-avdevice \
    --disable-encoders --enable-encoder=png,mjpeg --disable-muxers \
    --enable-w32threads --enable-zlib --enable-libdav1d \
    && make -j"$JOBS" && make install && touch .mm-done-win) >/dev/null
# Контроль конфигурации FFmpeg: потоки есть, GPL нет.
grep -q '^#define HAVE_W32THREADS 1' "$SRC/ffmpeg/config.h" || { echo "!! ffmpeg без потоков" >&2; exit 1; }
grep -q '^#define CONFIG_GPL 0' "$SRC/ffmpeg/config.h" || { echo "!! ffmpeg с GPL" >&2; exit 1; }

# ---- mpv -----------------------------------------------------------------------
# Видео — только через render API (plain-gl), звук — WASAPI.
rm -rf "$SRC/mpv/build-win"
LDFLAGS="-static-libgcc -static-libstdc++ -Wl,-Bstatic -lwinpthread -Wl,-Bdynamic" \
meson setup "$SRC/mpv/build-win" "$SRC/mpv" \
    --cross-file "$CROSS" --prefix "$PREFIX" --libdir lib --buildtype release \
    --default-library shared --prefer-static --auto-features=disabled \
    -Dgpl=false -Dlibmpv=true -Dcplayer=false -Dtests=false \
    -Dgl=enabled -Dplain-gl=enabled \
    -Dwasapi=enabled \
    -Dzlib=enabled -Dwin32-threads=enabled \
    -Dmanpage-build=disabled -Dhtml-build=disabled -Dpdf-build=disabled
ninja -C "$SRC/mpv/build-win" -j"$JOBS"

cp "$SRC/mpv/build-win/libmpv-2.dll" "$OUT/libmpv-2.dll"
"$HOST-strip" --strip-unneeded "$OUT/libmpv-2.dll"

# ---- Проверки ------------------------------------------------------------------
# Разрешены только системные DLL Windows (никаких libgcc/libstdc++/winpthread).
echo "== Импорты DLL:"
"$HOST-objdump" -p "$OUT/libmpv-2.dll" | awk '/DLL Name:/ {print $3}' | tee "$OUT/needed.txt"
if grep -iE '^(lib|mingw|zlib|avcodec|avformat|avutil|avfilter|swscale|swresample|placebo|ass|freetype|harfbuzz|fribidi|dav1d)' "$OUT/needed.txt"; then
    echo "!! DLL тянет несистемные библиотеки (см. выше)" >&2
    exit 1
fi
# Без grep -q: он выходит раньше objdump, и pipefail видит SIGPIPE.
EXPORTS=$("$HOST-objdump" -p "$OUT/libmpv-2.dll")
grep -c 'mpv_render_context_create' <<<"$EXPORTS" >/dev/null \
    || { echo "!! нет экспорта render API" >&2; exit 1; }

# ---- Исходники для LGPL --------------------------------------------------------
write_sources "$OUT" "$0"
ls -la "$OUT"
