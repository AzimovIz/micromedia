use std::hash::{Hash, Hasher};
use std::path::PathBuf;

fn main() {
    slint_build::compile("ui/main.slint").expect("Slint build failed");
    embed_libmpv();
}

/// Вшивает libmpv в бинарник, если задан `MICROMEDIA_EMBED_MPV=<путь к .so/.dll>`
/// (так делает релизная сборка). Без переменной бинарник собирается как раньше:
/// libmpv ищется в системе и в appdata/libs.
fn embed_libmpv() {
    println!("cargo::rustc-check-cfg=cfg(embedded_mpv)");
    println!("cargo::rerun-if-env-changed=MICROMEDIA_EMBED_MPV");
    let Some(src) = std::env::var_os("MICROMEDIA_EMBED_MPV").filter(|s| !s.is_empty()) else {
        return;
    };
    let src = PathBuf::from(src);
    println!("cargo::rerun-if-changed={}", src.display());
    let bytes = std::fs::read(&src)
        .unwrap_or_else(|e| panic!("MICROMEDIA_EMBED_MPV={}: {e}", src.display()));

    // Хэш содержимого — в имени распакованного файла: новая версия библиотеки
    // не перепутается со старой, распакованной прошлой сборкой.
    let mut h = std::collections::hash_map::DefaultHasher::new();
    bytes.hash(&mut h);
    let hash = format!("{:016x}", h.finish());

    let out = PathBuf::from(std::env::var_os("OUT_DIR").unwrap());
    std::fs::write(out.join("libmpv.bin"), &bytes).expect("запись libmpv.bin");
    std::fs::write(out.join("libmpv.hash"), &hash).expect("запись libmpv.hash");
    println!("cargo::rustc-cfg=embedded_mpv");
    println!(
        "cargo::warning=libmpv вшита: {} ({} МБ, {hash})",
        src.display(),
        bytes.len() / (1024 * 1024)
    );
}
