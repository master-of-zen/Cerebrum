//! Scanner and isolated desktop scene worker.
mod presets;
mod serve;
mod session;
mod wallpaper;
use std::{env, io, path::PathBuf, process::ExitCode};

const USAGE: &str = "Usage: cerebrum-worker (scan|serve|colors) <vault-directory>
       cerebrum-worker (presets|wallpaper) < request.json";

fn main() -> ExitCode {
    let mut args = env::args_os().skip(1);
    match (args.next(), args.next(), args.next()) {
        (Some(command), Some(path), None)
            if (command == "scan" || command == "serve" || command == "colors")
                && !path.is_empty() =>
        {
            let result = if command == "serve" {
                serve::run(path.into())
            } else if command == "colors" {
                serve::inspect(path.into())
            } else {
                scan(path.into())
            };
            match result {
                Ok(()) => ExitCode::SUCCESS,
                Err(error) => {
                    eprintln!("Cerebrum: {error}");
                    ExitCode::FAILURE
                }
            }
        }
        (Some(command), None, None) if command == "presets" || command == "wallpaper" => {
            let result = if command == "presets" {
                presets::run()
            } else {
                wallpaper::run()
            };
            match result {
                Ok(()) => ExitCode::SUCCESS,
                Err(e) => {
                    eprintln!("{e}");
                    ExitCode::FAILURE
                }
            }
        }
        (Some(flag), None, None) if flag == "--help" || flag == "-h" => {
            println!("{USAGE}");
            ExitCode::SUCCESS
        }
        _ => {
            eprintln!("{USAGE}");
            ExitCode::from(2)
        }
    }
}

fn scan(root: PathBuf) -> io::Result<()> {
    let graph = cerebrum_core::load_vault(&root)?;
    println!("Notes: {}", graph.notes.len());
    println!("Directed links: {}", graph.links.len());
    println!("Unresolved references: {}", graph.unresolved);
    println!("Ambiguous references: {}", graph.ambiguous);
    Ok(())
}
