use std::{path::Path, process::Command};

pub fn check(path: &Path) -> Result<(), String> {
    let name = path.file_name().unwrap().to_str().unwrap();
    let listed = Command::new("sh")
        .args([
            "-c",
            "grep \" $0$\" SHA256SUMS | shasum -a 256 -c --status",
            name,
        ])
        .current_dir(path.parent().unwrap())
        .output()
        .is_ok_and(|output| output.status.success());
    if !listed {
        return Err(format!(
            "{name} is missing or outdated: run flutter/tool/fetch_keys.sh"
        ));
    }
    Ok(())
}
