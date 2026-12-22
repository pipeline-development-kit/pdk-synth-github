//! Acceptance tests for WP-01: the binary exists and prints its version.
//! The plugin protocol (`describe`/`synth`) arrives in WP09.

use std::process::Command;

fn run(args: &[&str]) -> (String, i32) {
    let output = Command::new(env!("CARGO_BIN_EXE_pdk-synth-github"))
        .args(args)
        .output()
        .expect("failed to run pdk-synth-github");
    (
        String::from_utf8(output.stdout).expect("stdout is not UTF-8"),
        output.status.code().expect("terminated by signal"),
    )
}

fn expected() -> String {
    format!("pdk-synth-github {}\n", env!("CARGO_PKG_VERSION"))
}

#[test]
fn version_flag_prints_package_name_and_version() {
    assert_eq!(run(&["--version"]), (expected(), 0));
}

#[test]
fn no_arguments_prints_version() {
    assert_eq!(run(&[]), (expected(), 0));
}
