# Версии компонентов libmpv — общие для Linux и Windows (меняются только здесь).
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

# Версии и исходники — рядом с библиотекой (для LGPL).
write_sources() { # write_sources <out> <скрипт сборки>
    local out=$1 script=$2
    {
        echo "mpv $MPV_VER, ffmpeg $FFMPEG_VER, libplacebo $PLACEBO_VER, dav1d $DAV1D_VER,"
        echo "libass $LIBASS_VER, fribidi $FRIBIDI_VER, harfbuzz $HARFBUZZ_VER,"
        echo "freetype $FREETYPE_VER, zlib $ZLIB_VER"
    } > "$out/VERSIONS.txt"
    tar -C "$SRC" --exclude='build*' --exclude=.git -czf "$out/libmpv-sources.tar.gz" .
    cp "$script" "$(dirname "$script")/versions.sh" "$out/"
}
