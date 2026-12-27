use std::{fs, io::Read, path::Path};

pub fn check(path: &Path) -> Result<(), String> {
    let mut head = Vec::new();
    fs::File::open(path)
        .and_then(|file| file.take(40).read_to_end(&mut head))
        .map_err(|e| format!("cannot read {}: {e}", path.display()))?;
    if head.starts_with(b"version https://git-lfs") {
        return Err(format!(
            "{} is a Git LFS pointer: run `git lfs pull`",
            path.display()
        ));
    }
    Ok(())
}
