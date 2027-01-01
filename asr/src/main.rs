//! Speech to text on this Mac, one recording per run: `tly web` starts it with the audio on stdin and reads
//! `{"text":"…","seconds":4.2}` from stdout. Apart from `tly`, so that a fault in the engine cannot take the
//! bridge down and its memory goes away with it. Nothing is written to disk.

use std::io::{Read, Write};
use std::process::ExitCode;

const RATE: usize = 16_000;
/// What the page records at most (3 min and a little), 16-bit mono.
const MAX_BYTES: u64 = 44 + 200 * RATE as u64 * 2;

fn main() -> ExitCode {
    match run() {
        Ok(line) => {
            let _ = writeln!(std::io::stdout(), "{line}");
            ExitCode::SUCCESS
        }
        Err(e) => {
            eprintln!("{e}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<String, String> {
    let (mut model, mut vad, mut lang) = (None, None, None);
    let mut args = std::env::args().skip(1);
    while let Some(flag) = args.next() {
        let value = args.next().ok_or_else(|| format!("{flag} needs a value"))?;
        match flag.as_str() {
            "--model" => model = Some(value),
            "--vad" => vad = Some(value),
            "--lang" => lang = Some(value),
            _ => return Err(format!("unknown option {flag}")),
        }
    }
    let usage = "usage: tly-asr --model <tzf> --vad <onnx> --lang <code> < audio.wav";
    let (Some(model), Some(vad), Some(lang)) = (model, vad, lang) else { return Err(usage.into()) };

    let mut wav = Vec::new();
    std::io::stdin().take(MAX_BYTES + 1).read_to_end(&mut wav).map_err(|e| e.to_string())?;
    if wav.len() as u64 > MAX_BYTES {
        return Err("the recording is too long".into());
    }
    let pcm = samples(&wav)?;

    let mut models = tinyasr::Models::load_file(&model, &vad)?;
    // Half the cores: the engine gains little past the fast ones, and the agents are working too.
    let cores = std::thread::available_parallelism().map_or(1, |n| n.get());
    models.set_threads((cores / 2).clamp(1, 4));
    let mut file = tinyasr::Transcription::new(&models, &lang, tinyasr::DEFAULT_BEAM)?;
    // The voice detector needs a moment of silence to settle: without it, speech that starts at once is lost.
    let quiet = [0.0; RATE / 2];
    file.push(&quiet);
    file.push(&pcm);
    file.push(&quiet);
    file.finish();
    let mut text = String::new();
    for word in file.flatten() {
        if !word.join && !text.is_empty() {
            text.push(' ');
        }
        text.push_str(&word.text);
    }
    Ok(format!("{{\"text\":{},\"seconds\":{:.2}}}", json(&text), pcm.len() as f32 / RATE as f32))
}

/// Only what the page sends: PCM, 16 bits, 16 kHz, mono.
fn samples(wav: &[u8]) -> Result<Vec<f32>, String> {
    let u16_at = |at: usize| wav.get(at..at + 2).map(|b| u16::from_le_bytes([b[0], b[1]]));
    let u32_at = |at: usize| wav.get(at..at + 4).map(|b| u32::from_le_bytes([b[0], b[1], b[2], b[3]]) as usize);
    if wav.get(..4) != Some(b"RIFF") || wav.get(8..12) != Some(b"WAVE") {
        return Err("not a WAV file".into());
    }
    let (mut at, mut format_ok) = (12, false);
    while let (Some(id), Some(len)) = (wav.get(at..at + 4), u32_at(at + 4)) {
        let body = at + 8;
        if id == b"fmt " {
            format_ok = (u16_at(body), u16_at(body + 2), u32_at(body + 4), u16_at(body + 14))
                == (Some(1), Some(1), Some(RATE), Some(16));
        } else if id == b"data" {
            if !format_ok {
                break;
            }
            let end = body.saturating_add(len).min(wav.len());
            return Ok(wav[body..end].chunks_exact(2).map(|b| i16::from_le_bytes([b[0], b[1]]) as f32 / 32768.0).collect());
        }
        at = body.saturating_add(len).saturating_add(len & 1);
    }
    Err("the audio must be 16-bit mono PCM at 16 kHz".into())
}

fn json(text: &str) -> String {
    let mut out = String::from("\"");
    for c in text.chars() {
        match c {
            '"' | '\\' => out.extend(['\\', c]),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn wav(rate: u32, pcm: &[i16]) -> Vec<u8> {
        let mut out = Vec::from(*b"RIFF\0\0\0\0WAVEfmt ");
        out.extend(16u32.to_le_bytes());
        out.extend([1, 0, 1, 0]);
        out.extend(rate.to_le_bytes());
        out.extend((rate * 2).to_le_bytes());
        out.extend([2, 0, 16, 0]);
        out.extend(b"LIST\x03\0\0\0abc\0data");
        out.extend((pcm.len() as u32 * 2).to_le_bytes());
        out.extend(pcm.iter().flat_map(|s| s.to_le_bytes()));
        out
    }

    #[test]
    fn reads_what_the_page_sends() {
        assert_eq!(samples(&wav(16_000, &[0, 16384, -32768])).unwrap(), [0.0, 0.5, -1.0]);
    }

    #[test]
    fn refuses_anything_else() {
        assert!(samples(b"").is_err());
        assert!(samples(b"RIFF").is_err());
        assert!(samples(&wav(44_100, &[1, 2])).is_err());
        let whole = wav(16_000, &[1, 2, 3]);
        for cut in 0..whole.len() {
            let _ = samples(&whole[..cut]); // never panics
        }
        let mut huge = whole.clone();
        huge[16..20].copy_from_slice(&u32::MAX.to_le_bytes());
        assert!(samples(&huge).is_err());
    }

    #[test]
    fn escapes_json() {
        assert_eq!(json("a\"b\\c\nñ"), "\"a\\\"b\\\\c\\u000añ\"");
    }
}
