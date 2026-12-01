use std::{
    collections::HashMap,
    io::{self, BufRead, Write},
};

const VERSION: &str = env!("HANDOFF_WORKER_VERSION");

fn worker() -> io::Result<()> {
    let mut output = io::stdout().lock();
    let mut held = HashMap::new();
    writeln!(output, "ready {VERSION}")?;
    output.flush()?;

    for line in io::stdin().lock().lines() {
        let line = line?;
        let fields: Vec<_> = line.splitn(4, ' ').collect();
        match fields.as_slice() {
            ["run", id, "echo", payload] => writeln!(output, "reply {id} {VERSION} {payload}")?,
            ["run", id, "hold", payload] => {
                held.insert(id.to_string(), payload.to_string());
                writeln!(output, "started {id} {VERSION}")?;
            }
            ["release", id] => {
                if let Some(payload) = held.remove(*id) {
                    writeln!(output, "reply {id} {VERSION} {payload}")?;
                }
            }
            _ => {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidInput,
                    "bad worker command",
                ))
            }
        }
        output.flush()?;
    }
    Ok(())
}

fn main() -> io::Result<()> {
    worker()
}
