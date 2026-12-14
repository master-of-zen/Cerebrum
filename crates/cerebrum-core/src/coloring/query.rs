//! A bounded subset of Obsidian search for color groups. Compile on a style
//! change, never during projection. No note body is needed to run a query.
use crate::{NoteMetadata, metadata::valid_tag};

pub(super) struct Note<'a> {
    pub path: &'a str,
    pub meta: &'a NoteMetadata,
    pub links: usize,
}

const HELP: &str = "Use path:, file:, tag:, [property:value] or links:.";
type Result<T> = std::result::Result<T, &'static str>;

pub(super) enum Query {
    Path(String),
    File(String),
    Tag(String),
    Property(String, Vec<Test>),
    Links(Compare, usize),
    Not(Box<Query>),
    All(Vec<Query>),
    Any(Vec<Query>),
}

pub(super) enum Test {
    Text(String),
    Null,
    Number(Compare, f64),
}

#[derive(Clone, Copy)]
pub(super) enum Compare {
    Equal,
    Less,
    LessEqual,
    Greater,
    GreaterEqual,
}

impl Compare {
    fn split(s: &str) -> (Self, &str) {
        for (op, cmp) in [
            ("<=", Self::LessEqual),
            (">=", Self::GreaterEqual),
            ("<", Self::Less),
            (">", Self::Greater),
            ("=", Self::Equal),
        ] {
            if let Some(n) = s.strip_prefix(op) {
                return (cmp, n.trim());
            }
        }
        (Self::Equal, s)
    }

    fn matches<T: PartialOrd>(self, actual: T, expected: T) -> bool {
        match self {
            Self::Equal => actual == expected,
            Self::Less => actual < expected,
            Self::LessEqual => actual <= expected,
            Self::Greater => actual > expected,
            Self::GreaterEqual => actual >= expected,
        }
    }
}

impl Query {
    pub(super) fn parse(text: &str) -> Result<Self> {
        let mut input = text.trim();
        let query = Self::expression(&mut input, 0)?;
        if !input.is_empty() {
            return Err("Unexpected closing parenthesis.");
        }
        Ok(query)
    }

    // Whitespace means AND. OR joins alternatives. Protect whitespace inside
    // quoted paths and bracketed properties while scanning individual terms.
    fn expression(input: &mut &str, depth: usize) -> Result<Self> {
        if depth > 12 {
            return Err("Too many nested groups.");
        }
        let mut alternatives = Vec::new();
        let mut group = Vec::new();
        loop {
            *input = input.trim_start();
            if input.is_empty() || input.starts_with(')') {
                break;
            }
            let negate = input.starts_with('-');
            if negate {
                *input = &input[1..];
            }
            let term = if let Some(rest) = input.strip_prefix('(') {
                *input = rest;
                let inner = Self::expression(input, depth + 1)?;
                *input = input.strip_prefix(')').ok_or("Close the parenthesis.")?;
                inner
            } else {
                let mut quoted = false;
                let mut brackets = 0usize;
                let mut end = input.len();
                let mut escaped = false;
                for (at, c) in input.char_indices() {
                    if escaped {
                        escaped = false;
                        continue;
                    }
                    match c {
                        '\\' if quoted => escaped = true,
                        '"' => quoted = !quoted,
                        _ if quoted => {}
                        '[' => brackets += 1,
                        ']' => brackets = brackets.checked_sub(1).ok_or("Unexpected ].")?,
                        _ if brackets == 0 && (c.is_whitespace() || c == '(' || c == ')') => {
                            end = at;
                            break;
                        }
                        _ => {}
                    }
                }
                if quoted || brackets != 0 {
                    return Err("Close the quote or square bracket.");
                }
                let (part, rest) = input.split_at(end);
                *input = rest;
                if !negate && part.eq_ignore_ascii_case("OR") {
                    alternatives.push(Self::and(std::mem::take(&mut group))?);
                    continue;
                }
                Self::term(part)?
            };
            group.push(if negate {
                Self::Not(Box::new(term))
            } else {
                term
            });
        }
        if alternatives.is_empty() {
            return Self::and(group);
        }
        alternatives.push(Self::and(group)?);
        Ok(Self::Any(alternatives))
    }

    fn and(mut group: Vec<Self>) -> Result<Self> {
        match group.len() {
            0 => Err("Enter a search term."),
            1 => Ok(group.pop().unwrap()),
            _ => Ok(Self::All(group)),
        }
    }

    fn term(part: &str) -> Result<Self> {
        fn value(text: &str) -> String {
            let s = text.trim();
            s.strip_prefix('"')
                .and_then(|s| s.strip_suffix('"'))
                .unwrap_or(s)
                .replace("\\\"", "\"")
                .to_lowercase()
        }
        if let Some(property) = part.strip_prefix('[').and_then(|p| p.strip_suffix(']')) {
            let (key, text) = property
                .split_once(':')
                .map_or((property, None), |(k, v)| (k, Some(v)));
            let name = value(key);
            if name.is_empty() {
                return Err("Enter a property name.");
            }
            let mut tests = Vec::new();
            if let Some(text) = text {
                let mut start = 0;
                let mut quoted = false;
                for (at, c) in text.char_indices().chain([(text.len(), '\0')]) {
                    if c == '"' && !text[..at].ends_with('\\') {
                        quoted = !quoted;
                    }
                    if at != text.len() && (quoted || !text[at..].starts_with(" OR ")) {
                        continue;
                    }
                    let raw = text.get(start..at).ok_or("Enter a property value.")?.trim();
                    start = at + 4;
                    if raw.is_empty() {
                        return Err("Enter a property value or use [name] for any value.");
                    }
                    tests.push(if raw.eq_ignore_ascii_case("null") {
                        Test::Null
                    } else if raw.starts_with(['<', '>']) {
                        let (cmp, n) = Compare::split(raw);
                        let n = n
                            .parse::<f64>()
                            .ok()
                            .filter(|n| n.is_finite())
                            .ok_or("Enter a number after the comparison.")?;
                        Test::Number(cmp, n)
                    } else {
                        Test::Text(value(raw))
                    });
                }
            }
            return Ok(Self::Property(name, tests));
        }
        let (op, parameter) = if part.starts_with('#') {
            ("tag", part)
        } else {
            part.split_once(':').ok_or(HELP)?
        };
        let needle = value(parameter);
        if needle.is_empty() {
            return Err("Enter a value after the operator.");
        }
        match op.to_ascii_lowercase().as_str() {
            "path" => Ok(Self::Path(needle)),
            "file" => Ok(Self::File(needle)),
            "tag" => {
                let tag = needle.strip_prefix('#').unwrap_or(&needle);
                if !valid_tag(tag) {
                    return Err("Enter a tag such as #work or #work/active.");
                }
                Ok(Self::Tag(tag.to_owned()))
            }
            "links" => {
                let (cmp, n) = Compare::split(&needle);
                Ok(Self::Links(
                    cmp,
                    n.parse().map_err(|_| "Use links:0 or links:>=5.")?,
                ))
            }
            _ => Err(HELP),
        }
    }

    pub(super) fn matches(&self, note: &Note<'_>) -> bool {
        match self {
            Self::Path(path) => note.path.contains(path),
            Self::File(name) => note.path.rsplit('/').next().unwrap().contains(name),
            Self::Tag(tag) => note.meta.tags.iter().any(|v| {
                v.strip_prefix(tag)
                    .is_some_and(|tail| tail.is_empty() || tail.starts_with('/'))
            }),
            Self::Property(name, tests) => note.meta.properties.get(name).is_some_and(|prop| {
                tests.is_empty()
                    || tests.iter().any(|test| match test {
                        Test::Null => prop.is_null,
                        Test::Text(s) => prop.values.contains(s),
                        Test::Number(cmp, n) => prop
                            .values
                            .iter()
                            .any(|v| v.parse::<f64>().is_ok_and(|value| cmp.matches(value, *n))),
                    })
            }),
            Self::Links(cmp, n) => cmp.matches(note.links, *n),
            Self::Not(inner) => !inner.matches(note),
            Self::All(children) => children.iter().all(|q| q.matches(note)),
            Self::Any(children) => children.iter().any(|q| q.matches(note)),
        }
    }
}
