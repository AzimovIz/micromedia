#!/usr/bin/env bash
# Сборка самодостаточного libmpv.so для MicroMedia (Linux x86_64, glibc >= 2.28).
#
# Запускается ВНУТРИ контейнера quay.io/pypa/manylinux_2_28_x86_64:
#   docker run --rm -v "$PWD:/work" -w /work quay.io/pypa/manylinux_2_28_x86_64 \
#       bash ci/libmpv/build-linux.sh /work/out
#
# Все зависимости (ffmpeg, libplacebo, libass, freetype, harfbuzz, fribidi,
# dav1d, zlib) собираются статически и вшиваются в libmpv.so. Снаружи
# остаются только glibc, libstdc++/libgcc_s и библиотеки, которые есть в любой
# десктопной системе (звук: libpulse, libasound; шрифты: libfontconfig).
#
# Лицензия результата: LGPL-2.1-or-later (mpv -Dgpl=false, ffmpeg без --enable-gpl).
# Рядом с .so кладётся архив исходников всех компонентов — для соблюдения LGPL.
set -euo pipefail

OUT="${1:-/work/out}"
JOBS="${JOBS:-$(nproc)}"

# shellcheck source=versions.sh
source "$(dirname "$0")/versions.sh"
PREFIX=/tmp/mm-prefix
mkdir -p "$PREFIX" "$OUT"

# ---- Инструменты ---------------------------------------------------------------
dnf install -y -q nasm pulseaudio-libs-devel alsa-lib-devel fontconfig-devel >/dev/null
PY=/opt/python/cp312-cp312/bin
"$PY/pip" install -q meson ninja jinja2
export PATH="$PY:$PATH"

export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:$PREFIX/lib64/pkgconfig"
export CFLAGS="-O2 -fPIC"
export CXXFLAGS="-O2 -fPIC"

MESON_STATIC=(--prefix "$PREFIX" --libdir lib --buildtype release
              --default-library static -Db_staticpic=true)

# ---- Исходники ---------------------------------------------------------------
fetch_all

# ---- Зависимости (статически, PIC) ---------------------------------------------
(cd "$SRC/zlib" && ./configure --prefix="$PREFIX" --libdir="$PREFIX/lib" --static \
    && make -j"$JOBS" && make install) >/dev/null

meson_build() { # meson_build <dir> [опции...]
    local dir=$1; shift
    meson setup "$SRC/$dir/build" "$SRC/$dir" "${MESON_STATIC[@]}" "$@"
    ninja -C "$SRC/$dir/build" -j"$JOBS"
    ninja -C "$SRC/$dir/build" install
}

meson_build dav1d -Denable_tools=false -Denable_tests=false -Denable_examples=false
meson_build freetype -Dharfbuzz=disabled -Dpng=disabled -Dbzip2=disabled \
    -Dbrotli=disabled -Dzlib=disabled
meson_build fribidi -Ddocs=false -Dtests=false -Dbin=false
meson_build harfbuzz -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled \
    -Dcairo=disabled -Dicu=disabled -Dtests=disabled -Ddocs=disabled \
    -Dutilities=disabled -Dintrospection=disabled
meson_build libass -Dfontconfig=enabled -Dasm=enabled -Dtest=disabled \
    -Dprofile=disabled -Dfuzz=disabled
meson_build placebo -Dvulkan=disabled -Dopengl=enabled -Dd3d11=disabled \
    -Dglslang=disabled -Dshaderc=disabled -Dlcms=disabled -Ddovi=disabled \
    -Dlibdovi=disabled -Dunwind=disabled -Dxxhash=disabled \
    -Ddemos=false -Dtests=false

# libplacebo и harfbuzz частично на C++, а их .pc не говорят об этом линкеру:
# mpv линкуется как C-проект, и без -lstdc++ в .so остаются неразрешённые
# символы (std::from_chars). С prefer-static libstdc++ вшивается целиком.
for pc in libplacebo harfbuzz; do
    sed -i 's/^Libs: \(.*\)$/Libs: \1 -lstdc++/' "$PREFIX/lib/pkgconfig/$pc.pc"
done

# FFmpeg: LGPL (без --enable-gpl/--enable-nonfree), только то, что нужно для
# воспроизведения локальных файлов. --disable-autodetect выключает и потоки —
# --enable-pthreads обязателен, иначе декодирование идёт в один поток.
(cd "$SRC/ffmpeg" && ./configure --prefix="$PREFIX" --libdir="$PREFIX/lib" \
    --enable-static --disable-shared --enable-pic \
    --disable-programs --disable-doc --disable-debug \
    --disable-autodetect --disable-network --disable-devices --disable-avdevice \
    --disable-encoders --enable-encoder=png,mjpeg --disable-muxers \
    --enable-pthreads --enable-zlib --enable-libdav1d \
    --pkg-config-flags=--static \
    && make -j"$JOBS" && make install) >/dev/null
# Контроль конфигурации FFmpeg: потоки есть, GPL нет.
grep -q '^#define HAVE_PTHREADS 1' "$SRC/ffmpeg/config.h" || { echo "!! ffmpeg без pthreads" >&2; exit 1; }
grep -q '^#define CONFIG_GPL 0' "$SRC/ffmpeg/config.h" || { echo "!! ffmpeg с GPL" >&2; exit 1; }

# ---- mpv -----------------------------------------------------------------------
# --auto-features=disabled: всё выключено, включаем только нужное.
# Видео — только через render API (plain-gl: GL-функции даёт приложение).
LDFLAGS="-Wl,--exclude-libs,ALL -Wl,--as-needed -static-libgcc" \
meson setup "$SRC/mpv/build" "$SRC/mpv" \
    --prefix "$PREFIX" --libdir lib --buildtype release \
    --default-library shared --prefer-static --auto-features=disabled \
    -Dgpl=false -Dlibmpv=true -Dcplayer=false -Dtests=false \
    -Dgl=enabled -Dplain-gl=enabled \
    -Dpulse=enabled -Dalsa=enabled \
    -Dzlib=enabled -Diconv=enabled \
    -Dmanpage-build=disabled -Dhtml-build=disabled -Dpdf-build=disabled
ninja -C "$SRC/mpv/build" -j"$JOBS"

LIB=$(readlink -f "$SRC/mpv/build/libmpv.so")
cp "$LIB" "$OUT/libmpv.so"
strip --strip-unneeded "$OUT/libmpv.so"

# ---- Проверки ------------------------------------------------------------------
# Разрешены только библиотеки, которые гарантированно есть в десктопной системе.
ALLOWED='^(ld-linux-x86-64|libc|libm|libdl|libpthread|librt|libstdc\+\+|libgcc_s|libpulse|libasound|libfontconfig)\.so'
echo "== NEEDED:"
readelf -d "$OUT/libmpv.so" | awk '/NEEDED/ {gsub(/[\[\]]/, "", $5); print $5}' | tee "$OUT/needed.txt"
if grep -vE "$ALLOWED" "$OUT/needed.txt"; then
    echo "!! Лишние зависимости (см. выше)" >&2
    exit 1
fi
echo "== Максимальные версии glibc / libstdc++:"
objdump -T "$OUT/libmpv.so" | grep -oE 'GLIBC_[0-9.]+' | sort -Vu | tail -1
objdump -T "$OUT/libmpv.so" | grep -oE 'GLIBCXX_[0-9.]+' | sort -Vu | tail -1 || echo "(libstdc++ вшит статически)"
# Неразрешённые символы, которых нет ни в одной из NEEDED, — сборка битая.
if ! python3 -c "import ctypes,sys; ctypes.CDLL(sys.argv[1])" "$OUT/libmpv.so"; then
    echo "!! libmpv.so не загружается" >&2
    exit 1
fi

# ---- Исходники для LGPL --------------------------------------------------------
write_sources "$OUT" "$0"
ls -la "$OUT"
