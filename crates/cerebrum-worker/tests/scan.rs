use std::{path::Path, process::Command};

fn worker() -> Command {
    Command::new(env!("CARGO_BIN_EXE_cerebrum-worker"))
}

#[test]
fn scan_prints_only_aggregate_counts() {
    let sample = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../examples/vault");
    let output = worker().arg("scan").arg(sample).output().unwrap();
    assert!(output.status.success());
    assert!(output.stderr.is_empty());
    assert_eq!(
        String::from_utf8(output.stdout).unwrap(),
        "Notes: 5\nDirected links: 5\nUnresolved references: 0\nAmbiguous references: 0\n"
    );
}

#[test]
fn invalid_invocations_fail_without_scanning_the_current_directory() {
    for args in [
        vec![],
        vec!["scan"],
        vec!["scan", ""],
        vec!["scan", ".", "extra"],
    ] {
        let output = worker().args(args).output().unwrap();
        assert_eq!(output.status.code(), Some(2));
        assert!(output.stdout.is_empty());
    }
    let output = worker().args(["scan", "Cargo.toml"]).output().unwrap();
    assert_eq!(output.status.code(), Some(1));
    assert!(output.stdout.is_empty());
}
