use rand::seq::SliceRandom;
use rand::Rng;

#[derive(Clone, Debug)]
pub struct GeneratorSpec {
    pub length: usize,
    pub lower: bool,
    pub upper: bool,
    pub digits: bool,
    pub symbols: bool,
    pub ambiguous: bool,
    pub words: usize,
    pub separator: String,
    pub capitalization: String,
}

impl Default for GeneratorSpec {
    fn default() -> Self {
        Self {
            length: 20,
            lower: true,
            upper: true,
            digits: true,
            symbols: true,
            ambiguous: false,
            words: 4,
            separator: "-".into(),
            capitalization: "lower".into(),
        }
    }
}

const LOWER: &[u8] = b"abcdefghijkmnopqrstuvwxyz";
const UPPER: &[u8] = b"ABCDEFGHJKLMNPQRSTUVWXYZ";
const DIGITS: &[u8] = b"23456789";
const SYMBOLS: &[u8] = b"!@#$%^&*()-_=+[]{};:,.?";
const LOWER_ALL: &[u8] = b"abcdefghijklmnopqrstuvwxyz";
const UPPER_ALL: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ";
const DIGITS_ALL: &[u8] = b"0123456789";

pub fn password(req: &GeneratorSpec) -> String {
    let length = req.length.clamp(4, 128);
    let (lower, upper, digits) = if req.ambiguous {
        (LOWER_ALL, UPPER_ALL, DIGITS_ALL)
    } else {
        (LOWER, UPPER, DIGITS)
    };
    let mut groups: Vec<&[u8]> = Vec::new();
    if req.lower { groups.push(lower); }
    if req.upper { groups.push(upper); }
    if req.digits { groups.push(digits); }
    if req.symbols { groups.push(SYMBOLS); }
    if groups.is_empty() { groups.push(lower); }

    let mut rng = rand::thread_rng();
    let mut out: Vec<u8> = Vec::with_capacity(length);
    for group in &groups {
        out.push(*group.choose(&mut rng).unwrap());
    }
    let all: Vec<u8> = groups.iter().flat_map(|g| g.iter().copied()).collect();
    while out.len() < length {
        out.push(*all.choose(&mut rng).unwrap());
    }
    out.shuffle(&mut rng);
    String::from_utf8_lossy(&out).into_owned()
}

const WORDS: &[&str] = &[
    "apple", "amber", "anchor", "aspen", "atlas", "aurora", "badger", "bamboo", "beacon", "birch",
    "bloom", "brave", "bridge", "breeze", "candle", "canyon", "cedar", "comet", "coral", "cosmos",
    "crystal", "dawn", "delta", "desert", "dragon", "dusk", "eagle", "echo", "ember", "forest",
    "frost", "garden", "glacier", "glimmer", "harbor", "hazel", "honey", "horizon", "island", "ivory",
    "jade", "jungle", "lapis", "lunar", "maple", "marble", "meadow", "meteor", "mint", "nebula",
    "ocean", "olive", "onyx", "opal", "orbit", "pebble", "pepper", "pixel", "prairie", "quartz",
    "raven", "reef", "river", "ruby", "saffron", "shadow", "silver", "solar", "stone", "summit",
    "sunset", "tiger", "topaz", "valley", "velvet", "willow", "winter", "zephyr",
];

pub fn passphrase(req: &GeneratorSpec) -> String {
    let count = req.words.clamp(2, 12);
    let mut rng = rand::thread_rng();
    let words: Vec<String> = (0..count)
        .map(|i| {
            let mut word = WORDS.choose(&mut rng).unwrap().to_string();
            match req.capitalization.as_str() {
                "upper" => word = word.to_uppercase(),
                "title" => word = word[..1].to_uppercase() + &word[1..],
                _ => {}
            }
            if i == 0 && req.capitalization == "first" {
                word = word[..1].to_uppercase() + &word[1..];
            }
            word
        })
        .collect();
    words.join(&req.separator)
}

/// Check whether a password is in a small list of extremely common passwords.
pub fn is_common_password(password: &str) -> bool {
    const COMMON: &[&str] = &[
        "password", "123456", "12345678", "123456789", "1234567890", "qwerty",
        "abc123", "letmein", "welcome", "admin", "iloveyou", "monkey", "dragon",
        "sunshine", "princess", "football", "baseball", "trustno1", "master",
        "hello", "freedom", "whatever", "qazwsx", "1q2w3e4r", "password1",
        "1234567", "654321", "111111", "000000", "123123", "qwerty123",
        "zaq12wsx", "1qaz2wsx", "passw0rd", "p@ssw0rd", "1234qwer", "a123456",
        "密码", "123456a", "woaini", "iloveu", "admin123", "root", "toor",
    ];
    let lower = password.trim().to_ascii_lowercase();
    COMMON.contains(&lower.as_str())
}

pub fn uuid() -> String {
    uuid::Uuid::new_v4().to_string()
}

pub fn strength(text: &str) -> (u32, String) {
    if text.is_empty() {
        return (0, "空".into());
    }
    let mut classes = 0;
    if text.chars().any(|c| c.is_ascii_lowercase()) { classes += 1; }
    if text.chars().any(|c| c.is_ascii_uppercase()) { classes += 1; }
    if text.chars().any(|c| c.is_ascii_digit()) { classes += 1; }
    if text.chars().any(|c| !c.is_ascii_alphanumeric()) { classes += 1; }
    let entropy = (text.chars().count() as f64) * (classes as f64 * 1.6 + 0.8);
    let score = entropy.clamp(0.0, 100.0) as u32;
    let label = match score {
        0..=35 => "弱",
        36..=59 => "中",
        60..=84 => "强",
        _ => "极强",
    };
    (score, label.into())
}
