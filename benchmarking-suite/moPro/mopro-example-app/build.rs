fn main() {
    #[cfg(feature = "groth16")]
    build_witness_programs();
}

#[cfg(feature = "groth16")]
fn build_witness_programs() {
    let dir = "./test-vectors/circom";
    let cflags = std::env::var("CFLAGS").unwrap_or_default();
    unsafe { std::env::set_var("CFLAGS", format!("-std=gnu17 {cflags}")) };
    rust_witness::transpile::transpile_wasm(dir.to_string());

    // Manual compilation of the generated C++ files if they exist (witnesscalc)
    // This fixes "Undefined symbol" errors when rust-witness fails to link correctly
    let witnesscalc_dir = std::path::Path::new(dir).join("witnesscalc");
    if witnesscalc_dir.exists() {
        let mut build = cc::Build::new();
        build.cpp(true);
        build.define("W2C2_LOOP_START", Some(""));

        // Collect C++ files
        let paths = std::fs::read_dir(&witnesscalc_dir).unwrap();
        let mut has_cpp = false;
        for path in paths {
            let path = path.unwrap().path();
            if path.extension().map_or(false, |e| e == "cpp") {
                build.file(&path);
                has_cpp = true;
                println!("cargo:warning=Compiling witness file: {:?}", path);
            }
        }

        if has_cpp {
            build.compile("witnesses");
            println!("cargo:rustc-link-lib=static=witnesses");
        }
    }
}
