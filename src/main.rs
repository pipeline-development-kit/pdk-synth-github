//! `pdk-synth-github`: the pdk synthesiser plugin for GitHub Actions.
//!
//! For now it only prints its version. The plugin protocol commands
//! (`describe` and `synth`) arrive in WP09.

fn main() {
    println!("{} {}", env!("CARGO_PKG_NAME"), env!("CARGO_PKG_VERSION"));
}
