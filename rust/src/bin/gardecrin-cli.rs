//! Gardecrin CLI — command-line access to KeePass-compatible databases.
//!
//! Subset of keepassxc-cli: inspect, search, show, add, generate, export,
//! import. All cryptography goes through the same Rust core as the GUI.

use std::io::{self, Write};
use std::path::PathBuf;

use rust_lib_gardecrin::core::crypto::OuterCipher;
use rust_lib_gardecrin::core::format;
use rust_lib_gardecrin::core::generator::{self, GeneratorSpec};
use rust_lib_gardecrin::core::keyfile;
use rust_lib_gardecrin::core::model::{Database, Entry, Group, Kdf};

fn usage() {
    eprintln!("Gardecrin CLI — KeePass-compatible database tool\n\n\
Usage:\n\
  gardecrin-cli create <file> [--name NAME] [--password PASS]\n\
  gardecrin-cli info <file> [--password PASS] [--keyfile FILE]\n\
  gardecrin-cli ls <file> [--password PASS] [--keyfile FILE] [query]\n\
  gardecrin-cli show <file> <title> [--password PASS] [--keyfile FILE] [--field FIELD]\n\
  gardecrin-cli add <file> <title> [--password PASS] [--keyfile FILE] [--user USER] [--entry-password PWD] [--url URL]\n\
  gardecrin-cli generate [--length N] [--no-symbols] [--words N]\n\
  gardecrin-cli export <file> [--password PASS] [--format csv|html]\n\
  gardecrin-cli import-csv <file> <csv> [--password PASS]\n\
  gardecrin-cli merge <file> <other> [--password PASS] [--keyfile FILE] [--other-password PASS] [--other-keyfile FILE]\n\n\
If --password is omitted, it is read from stdin (no echo on Windows).");
}

struct Args {
    cmd: String,
    file: Option<PathBuf>,
    extra: Vec<String>,
    password: Option<String>,
    keyfile: Option<PathBuf>,
    other_password: Option<String>,
    other_keyfile: Option<PathBuf>,
    name: Option<String>,
    user: Option<String>,
    entry_password: Option<String>,
    url: Option<String>,
    field: Option<String>,
    format: Option<String>,
    length: Option<usize>,
    words: Option<usize>,
    no_symbols: bool,
}

fn parse_args() -> Result<Args, String> {
    let mut it = std::env::args().skip(1);
    let cmd = it.next().ok_or("missing command")?;
    let mut args = Args {
        cmd, file: None, extra: vec![], password: None, keyfile: None,
        other_password: None, other_keyfile: None,
        name: None, user: None, entry_password: None, url: None, field: None,
        format: None, length: None, words: None, no_symbols: false,
    };
    while let Some(a) = it.next() {
        match a.as_str() {
            "--password" => args.password = Some(it.next().ok_or("--password needs value")?),
            "--keyfile" => args.keyfile = Some(PathBuf::from(it.next().ok_or("--keyfile needs value")?)),
            "--other-password" => args.other_password = Some(it.next().ok_or("--other-password needs value")?),
            "--other-keyfile" => args.other_keyfile = Some(PathBuf::from(it.next().ok_or("--other-keyfile needs value")?)),
            "--name" => args.name = Some(it.next().ok_or("--name needs value")?),
            "--user" => args.user = Some(it.next().ok_or("--user needs value")?),
            "--entry-password" => args.entry_password = Some(it.next().ok_or("--entry-password needs value")?),
            "--url" => args.url = Some(it.next().ok_or("--url needs value")?),
            "--field" => args.field = Some(it.next().ok_or("--field needs value")?),
            "--format" => args.format = Some(it.next().ok_or("--format needs value")?),
            "--length" => args.length = Some(it.next().ok_or("--length needs value")?.parse().map_err(|_| "bad length")?),
            "--words" => args.words = Some(it.next().ok_or("--words needs value")?.parse().map_err(|_| "bad words")?),
            "--no-symbols" => args.no_symbols = true,
            other if other.starts_with("--") => return Err(format!("unknown option {other}")),
            other => {
                if args.file.is_none() { args.file = Some(PathBuf::from(other)); }
                else { args.extra.push(other.to_string()); }
            }
        }
    }
    Ok(args)
}

fn password(args: &Args) -> Result<String, String> {
    if let Some(p) = &args.password { return Ok(p.clone()); }
    eprint!("Password: ");
    io::stderr().flush().ok();
    let mut s = String::new();
    io::stdin().read_line(&mut s).map_err(|e| e.to_string())?;
    Ok(s.trim_end().to_string())
}

fn keyfile_bytes(path: Option<&PathBuf>) -> Result<Option<Vec<u8>>, String> {
    path.map(|p| keyfile::read_keyfile(p)).transpose()
}

fn open_db(args: &Args) -> Result<Database, String> {
    let path = args.file.as_ref().ok_or("missing file")?;
    let bytes = std::fs::read(path).map_err(|e| format!("read {}: {e}", path.display()))?;
    format::open(&bytes, &password(args)?, keyfile_bytes(args.keyfile.as_ref())?)
}

fn save_db(args: &Args, db: &Database) -> Result<(), String> {
    let path = args.file.as_ref().ok_or("missing file")?;
    let bytes = format::save(db, &password(args)?, keyfile_bytes(args.keyfile.as_ref())?)?;
    std::fs::write(path, bytes).map_err(|e| e.to_string())
}

fn walk<'a>(group: &'a Group, out: &mut Vec<&'a Group>) {
    out.push(group);
    for g in &group.groups { walk(g, out); }
}

fn main() {
    if let Err(e) = run() {
        eprintln!("error: {e}");
        std::process::exit(1);
    }
}

fn run() -> Result<(), String> {
    let args = parse_args().unwrap_or_else(|e| {
        eprintln!("error: {e}");
        usage();
        std::process::exit(2);
    });
    match args.cmd.as_str() {
        "create" => {
            let path = args.file.as_ref().ok_or("missing file")?;
            if path.exists() { return Err("file already exists".into()); }
            let pw = password(&args)?;
            let db = Database::new(
                args.name.as_deref().unwrap_or("Gardecrin CLI"),
                Kdf::Argon2id {
                    salt: rust_lib_gardecrin::core::crypto::random_bytes(32),
                    memory: 64 * 1024 * 1024,
                    iterations: 2,
                    parallelism: 2,
                    version: 0x13,
                },
                OuterCipher::Aes256Cbc,
            );
            let bytes = format::save(&db, &pw, keyfile_bytes(args.keyfile.as_ref())?)?;
            std::fs::write(path, bytes).map_err(|e| e.to_string())?;
            println!("created {}", path.display());
        }
        "info" | "ls" | "show" | "add" | "export" | "import-csv" | "merge" => {
            let mut db = open_db(&args)?;
            match args.cmd.as_str() {
                "info" => {
                    println!("name: {}", db.meta.database_name);
                    println!("format: {}.{}", db.version_major, db.version_minor);
                    println!("cipher: {}", db.cipher.name());
                    println!("kdf: {}", match &db.kdf { Kdf::Aes { .. } => "AES-KDF", Kdf::Argon2d { .. } => "Argon2d", Kdf::Argon2id { .. } => "Argon2id" });
                    println!("entries: {}", db.root.entry_count());
                }
                "ls" => {
                    let query = args.extra.first().map(|s| s.to_ascii_lowercase()).unwrap_or_default();
                    let mut groups = Vec::new();
                    walk(&db.root, &mut groups);
                    for g in groups {
                        for e in &g.entries {
                            if query.is_empty() || e.title().to_ascii_lowercase().contains(&query)
                                || e.username().to_ascii_lowercase().contains(&query) {
                                println!("{}\t{}\t{}", e.title(), e.username(), e.get("URL"));
                            }
                        }
                    }
                }
                "show" => {
                    let title = args.extra.first().ok_or("missing title")?.to_ascii_lowercase();
                    let mut groups = Vec::new();
                    walk(&db.root, &mut groups);
                    let mut found = false;
                    for g in &groups {
                        for e in &g.entries {
                            if e.title().to_ascii_lowercase().contains(&title) {
                                found = true;
                                let key = args.field.as_deref();
                                if let Some(k) = key {
                                    println!("{}", e.get(k));
                                } else {
                                    println!("Title: {}", e.title());
                                    println!("UserName: {}", e.username());
                                    println!("Password: {}", e.get("Password"));
                                    println!("URL: {}", e.get("URL"));
                                    if !e.get("Notes").is_empty() { println!("Notes: {}", e.get("Notes")); }
                                }
                            }
                        }
                    }
                    if !found { return Err("entry not found".into()); }
                }
                "add" => {
                    let title = args.extra.first().ok_or("missing title")?;
                    let mut e = Entry::new();
                    e.set("Title", title.clone(), None);
                    e.set("UserName", args.user.clone().unwrap_or_default(), None);
                    e.set("Password", args.entry_password.clone().unwrap_or_default(), Some(true));
                    e.set("URL", args.url.clone().unwrap_or_default(), None);
                    db.root.entries.push(e);
                    save_db(&args, &db)?;
                    println!("added {title}");
                }
                "export" => {
                    let fmt = args.format.as_deref().unwrap_or("csv");
                    let mut groups = Vec::new();
                    walk(&db.root, &mut groups);
                    match fmt {
                        "csv" => {
                            println!("Group,Title,UserName,Password,URL,Notes");
                            for g in &groups {
                                for e in &g.entries {
                                    let row = [g.name.clone(), e.title().to_string(), e.username().to_string(), e.get("Password").to_string(), e.get("URL").to_string(), e.get("Notes").to_string()];
                                    println!("{}", row.iter().map(|v| format!("\"{}\"", v.replace('"', "\"\""))).collect::<Vec<_>>().join(","));
                                }
                            }
                        }
                        "html" => {
                            fn esc(s: &str) -> String {
                                s.replace('&', "&amp;")
                                    .replace('<', "&lt;")
                                    .replace('>', "&gt;")
                                    .replace('"', "&quot;")
                            }
                            println!("<html><body><table><tr><th>Group</th><th>Title</th><th>UserName</th><th>Password</th><th>URL</th></tr>");
                            for g in &groups {
                                for e in &g.entries {
                                    println!(
                                        "<tr><td>{}</td><td>{}</td><td>{}</td><td>{}</td><td>{}</td></tr>",
                                        esc(&g.name), esc(e.title()), esc(e.username()),
                                        esc(e.get("Password")), esc(e.get("URL"))
                                    );
                                }
                            }
                            println!("</table></body></html>");
                        }
                        _ => return Err("unsupported format".into()),
                    }
                }
                "import-csv" => {
                    fn parse_line(line: &str) -> Vec<String> {
                        let mut out = Vec::new();
                        let mut cur = String::new();
                        let mut quoted = false;
                        let mut chars = line.chars().peekable();
                        while let Some(c) = chars.next() {
                            if c == '"' {
                                if quoted && chars.peek() == Some(&'"') {
                                    cur.push('"');
                                    chars.next();
                                } else {
                                    quoted = !quoted;
                                }
                            } else if c == ',' && !quoted {
                                out.push(std::mem::take(&mut cur));
                            } else {
                                cur.push(c);
                            }
                        }
                        out.push(cur);
                        out
                    }
                    fn ensure_group<'a>(group: &'a mut Group, parts: &[&str]) -> &'a mut Group {
                        if parts.is_empty() {
                            return group;
                        }
                        let name = parts[0];
                        if !group.groups.iter().any(|g| g.name == name) {
                            group.groups.push(Group::new(name.to_string()));
                        }
                        let idx = group.groups.iter().position(|g| g.name == name).unwrap();
                        ensure_group(&mut group.groups[idx], &parts[1..])
                    }
                    let csv_path = PathBuf::from(args.extra.first().ok_or("missing csv path")?);
                    let content = std::fs::read_to_string(&csv_path).map_err(|e| e.to_string())?;
                    let mut lines = content.lines().filter(|l| !l.trim().is_empty());
                    let header = parse_line(lines.next().ok_or("empty csv")?);
                    let col = |name: &str| header.iter().position(|h| h.trim().eq_ignore_ascii_case(name));
                    let (gi, ti, ui, pi, li, ni) = (
                        col("Group"), col("Title"), col("UserName"),
                        col("Password"), col("URL"), col("Notes"),
                    );
                    let mut count = 0;
                    for line in lines {
                        let cells = parse_line(line);
                        let get = |idx: Option<usize>| -> String {
                            idx.and_then(|i| cells.get(i)).cloned().unwrap_or_default()
                        };
                        let mut e = Entry::new();
                        e.set("Title", get(ti), None);
                        e.set("UserName", get(ui), None);
                        e.set("Password", get(pi), Some(true));
                        e.set("URL", get(li), None);
                        let notes = get(ni);
                        if !notes.is_empty() {
                            e.set("Notes", notes, None);
                        }
                        let tags = get(col("Tags"));
                        if !tags.is_empty() {
                            e.tags = tags;
                        }
                        let group_name = get(gi);
                        let parts: Vec<&str> = group_name.split('/').map(str::trim).filter(|s| !s.is_empty()).collect();
                        let group = ensure_group(&mut db.root, &parts);
                        group.entries.push(e);
                        count += 1;
                    }
                    save_db(&args, &db)?;
                    println!("imported {count} entries");
                }
                "merge" => {
                    let other_path = PathBuf::from(args.extra.first().ok_or("missing other file")?);
                    let bytes = std::fs::read(&other_path).map_err(|e| e.to_string())?;
                    let other_pw = args.other_password.clone().or_else(|| args.password.clone()).unwrap_or_default();
                    let other_keyfile = args.other_keyfile.as_ref().or(args.keyfile.as_ref());
                    let other_key = keyfile_bytes(other_keyfile)?;
                    let source = format::open(&bytes, &other_pw, other_key)?;
                    let changes = rust_lib_gardecrin::core::vault::merge(&mut db, &source);
                    save_db(&args, &db)?;
                    println!("merged {changes} changes");
                }
                _ => unreachable!(),
            }
        }
        "generate" => {
            let spec = GeneratorSpec {
                length: args.length.unwrap_or(20),
                lower: true, upper: true, digits: true,
                symbols: !args.no_symbols, ambiguous: false,
                words: args.words.unwrap_or(4),
                separator: "-".into(), capitalization: "lower".into(),
            };
            if args.words.is_some() { println!("{}", generator::passphrase(&spec)); }
            else { println!("{}", generator::password(&spec)); }
        }
        _ => { usage(); return Err(format!("unknown command {}", args.cmd)); }
    }
    Ok(())
}
