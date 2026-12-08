# Third-party components

MicroMedia's own source code is licensed under the [MIT License](LICENSE).
The distributed binaries also contain the following third-party components.

## Slint (UI toolkit)

Used under the **Slint Royalty-free Desktop, Mobile, and Web Applications
License 2.0** (`LicenseRef-Slint-Royalty-free-2.0`). As required by its
attribution clause, the Slint badge is displayed in the project README, next
to the download link.

[![Made with Slint](https://raw.githubusercontent.com/slint-ui/slint/master/logo/MadeWithSlint-logo-whitebg.png)](https://slint.dev)

## libmpv and its dependencies (embedded)

The release binaries embed a libmpv library built by this project
(`ci/libmpv/`, workflow `.github/workflows/libmpv.yml`) in **LGPL mode**:
mpv with `-Dgpl=false`, FFmpeg without `--enable-gpl`/`--enable-nonfree`.
The combined library is licensed under the
**GNU Lesser General Public License v2.1 or later**.

| Component  | License |
|------------|---------|
| mpv        | LGPL-2.1-or-later (built with `-Dgpl=false`) |
| FFmpeg     | LGPL-2.1-or-later |
| libplacebo | LGPL-2.1-or-later |
| libass     | ISC |
| FriBidi    | LGPL-2.1-or-later |
| HarfBuzz   | MIT ("Old MIT") |
| FreeType   | FreeType License (FTL) |
| dav1d      | BSD-2-Clause |
| zlib       | Zlib |

Versions are listed in `VERSIONS.txt` of the corresponding `libmpv-*` release.

**LGPL compliance.** The library is not linked into MicroMedia: it is stored
inside the executable as a separate file, unpacked to `appdata/libs/` at start
and loaded dynamically. You can use your own build of libmpv instead:

- set `MICROMEDIA_MPV=/path/to/libmpv.so` (or `libmpv-2.dll`), or
- install mpv system-wide — a system libmpv takes precedence.

The complete corresponding source code of all components and the build scripts
are published as assets of each `libmpv-*` release
(`libmpv-sources.tar.gz`,
`build-*.sh`, `versions.sh`).

## Rust crates

All other Rust dependencies are under permissive licenses (MIT, Apache-2.0,
BSD, Zlib, ISC, Unicode-3.0, BSL-1.0, CC0, Unlicense). See `Cargo.lock` and
each crate's metadata for details.
