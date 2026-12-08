# shellcheck shell=bash
# Общее для сборок libmpv под Linux и Windows: версии компонентов (меняются
# только здесь), загрузка исходников и сборка meson-зависимостей.
# Перед подключением скрипт задаёт PREFIX, JOBS, MESON_STATIC и BUILD_SUBDIR.
MPV_VER=v0.42.0
FFMPEG_VER=n8.1.4
PLACEBO_VER=v7.387.0
DAV1D_VER=1.5.5
LIBASS_VER=0.17.5
FRIBIDI_VER=v1.0.18
HARFBUZZ_VER=15.2.0
FREETYPE_VER=VER-2-14-3
ZLIB_VER=v1.3.2

SRC="${SRC:-/tmp/mm-src}"

fetch() { # fetch <dir> <url> <tag> [--recursive]
    local dir=$1 url=$2 tag=$3; shift 3
    [ -d "$SRC/$dir" ] || git clone -q --depth 1 --branch "$tag" "$@" "$url" "$SRC/$dir"
}

fetch_all() {
    mkdir -p "$SRC"
    fetch zlib     https://github.com/madler/zlib          "$ZLIB_VER"
    fetch dav1d    https://github.com/videolan/dav1d        "$DAV1D_VER"
    fetch freetype https://github.com/freetype/freetype     "$FREETYPE_VER"
    fetch fribidi  https://github.com/fribidi/fribidi       "$FRIBIDI_VER"
    fetch harfbuzz https://github.com/harfbuzz/harfbuzz     "$HARFBUZZ_VER"
    fetch libass   https://github.com/libass/libass         "$LIBASS_VER"
    fetch placebo  https://github.com/haasn/libplacebo      "$PLACEBO_VER" --recursive
    fetch ffmpeg   https://github.com/FFmpeg/FFmpeg         "$FFMPEG_VER"
    fetch mpv      https://github.com/mpv-player/mpv        "$MPV_VER"
}

meson_build() { # meson_build <dir> [опции...]
    local dir=$1; shift
    local b="$SRC/$dir/$BUILD_SUBDIR"
    # Отметка готовности — повторный запуск в том же контейнере (отладка)
    # не пересобирает уже установленное.
    [ -f "$b/.mm-done" ] && return
    rm -rf "$b"
    meson setup "$b" "$SRC/$dir" "${MESON_STATIC[@]}" "$@"
    ninja -C "$b" -j"$JOBS"
    ninja -C "$b" install
    touch "$b/.mm-done"
}

# Зависимости mpv, собираемые meson (статически). Аргументы — опции libass,
# зависящие от платформы (провайдер шрифтов).
build_meson_deps() {
    meson_build dav1d -Denable_tools=false -Denable_tests=false -Denable_examples=false
    meson_build freetype -Dharfbuzz=disabled -Dpng=disabled -Dbzip2=disabled \
        -Dbrotli=disabled -Dzlib=disabled
    meson_build fribidi -Ddocs=false -Dtests=false -Dbin=false
    meson_build harfbuzz -Dfreetype=enabled -Dglib=disabled -Dgobject=disabled \
        -Dcairo=disabled -Dicu=disabled -Dtests=disabled -Ddocs=disabled \
        -Dutilities=disabled -Dintrospection=disabled
    meson_build libass "$@" -Dasm=enabled -Dtest=disabled -Dprofile=disabled -Dfuzz=disabled
    meson_build placebo -Dvulkan=disabled -Dopengl=enabled -Dd3d11=disabled \
        -Dglslang=disabled -Dshaderc=disabled -Dlcms=disabled -Ddovi=disabled \
        -Dlibdovi=disabled -Dunwind=disabled -Dxxhash=disabled \
        -Ddemos=false -Dtests=false

    # libplacebo и harfbuzz частично на C++, а их .pc не говорят об этом
    # линкеру: mpv линкуется как C-проект, и без -lstdc++ остаются
    # неразрешённые символы (std::from_chars). libstdc++ вшивается статически.
    local pc
    for pc in libplacebo harfbuzz; do
        grep -q -- '-lstdc++' "$PREFIX/lib/pkgconfig/$pc.pc" ||
            sed -i 's/^Libs: \(.*\)$/Libs: \1 -lstdc++/' "$PREFIX/lib/pkgconfig/$pc.pc"
    done
}

# Версии и исходники — рядом с библиотекой (для LGPL).
write_sources() { # write_sources <out> <скрипт сборки>
    local out=$1 script=$2
    {
        echo "mpv $MPV_VER, ffmpeg $FFMPEG_VER, libplacebo $PLACEBO_VER, dav1d $DAV1D_VER,"
        echo "libass $LIBASS_VER, fribidi $FRIBIDI_VER, harfbuzz $HARFBUZZ_VER,"
        echo "freetype $FREETYPE_VER, zlib $ZLIB_VER"
    } > "$out/VERSIONS.txt"
    tar -C "$SRC" --exclude='build*' --exclude=.git -czf "$out/libmpv-sources.tar.gz" .
    cp "$script" "$(dirname "$script")/common.sh" "$out/"
}
