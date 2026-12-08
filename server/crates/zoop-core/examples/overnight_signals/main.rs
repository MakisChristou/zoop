//! Offline replay using the same personal comparisons as the private brief.
use std::io::{self, BufRead};
use zoop_core::{OvernightRecord, replay_overnight};

fn main() -> io::Result<()> {
    let nights = io::stdin()
        .lock()
        .lines()
        .map(|line| {
            serde_json::from_str::<OvernightRecord>(&line?)
                .map_err(|_| io::Error::other("invalid overnight summary"))
        })
        .collect::<io::Result<Vec<_>>>()?;
    for (day, outcome) in replay_overnight(nights)? {
        println!("{day} {outcome:?}");
    }
    Ok(())
}
