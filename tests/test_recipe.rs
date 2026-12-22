//! Cross-check of the `test` recipe, run by nextest.
//!
//! `tests/sh/repo_layout_test.sh` checks the same recipe from the shell
//! suite. Neither suite can guard the line that runs it: `|| true`, a `-`
//! prefix or deleting that line silences the suite and its guard together.
//! Each suite therefore pins both lines, so a change to either line is caught
//! by the suite on the other line.

use std::path::Path;
use std::process::Command;

/// The body lines of `recipe`, exactly as written in the justfile.
fn recipe_body(recipe: &str) -> Vec<String> {
    // Read at run time, not with env!(): a test binary reused from a stale
    // target/ (say, in a copied checkout) must still read this justfile.
    let root = std::env::var_os("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR is not set");
    let justfile = Path::new(&root).join("justfile");
    let output = Command::new("just")
        .arg("--justfile")
        .arg(&justfile)
        .args(["--show", recipe])
        .output()
        .expect("failed to run just");
    assert!(output.status.success(), "just --show {recipe} failed");
    let text = String::from_utf8(output.stdout).expect("just output is not UTF-8");
    let header = format!("{recipe}:");
    text.lines()
        .skip_while(|line| !line.starts_with(&header))
        .skip(1)
        .take_while(|line| line.starts_with("    "))
        .map(|line| line["    ".len()..].to_string())
        .collect()
}

#[test]
fn test_recipe_runs_nextest_then_the_shell_suite_unguarded() {
    assert_eq!(
        recipe_body("test"),
        ["cargo nextest run --all-targets", "sh tests/sh/run.sh"]
    );
}
