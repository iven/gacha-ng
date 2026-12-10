//! FSRS-7 scheduling: the only module that touches the `fsrs` crate.
//!
//! Besides the model itself this module converts a review timestamp into the
//! whole days the model consumes.

use chrono::{DateTime, Utc};
use fsrs::{DEFAULT_PARAMETERS, FSRS, MemoryState};

use crate::cards::error::CardsError;

use super::model::{Memory, Outcome, Rating};

/// Retention the model schedules for.
const DESIRED_RETENTION: f32 = 0.9;

/// Seconds in a day, for the model's day-based inputs and outputs.
pub(crate) const SECONDS_PER_DAY: i64 = 86_400;

/// Whole days between `base` and `reviewed_at`, clamped at zero.
///
/// A negative difference can only happen for the first review of a card: the
/// acceptance window lets `reviewed_at` precede `created_at` by a few minutes,
/// and a new card has no memory state for the model to interpret it with.
pub(crate) fn elapsed_days(base: DateTime<Utc>, reviewed_at: DateTime<Utc>) -> u32 {
    let seconds = (reviewed_at - base).num_seconds().max(0);
    (seconds / SECONDS_PER_DAY) as u32
}

/// Wraps the FSRS model with the domain types of this context.
pub(crate) struct Scheduler {
    fsrs: FSRS,
}

impl Scheduler {
    /// Builds the model with the pinned FSRS-7 defaults.
    ///
    /// The parameters are compiled in, so a failure means the dependency is
    /// broken: this runs once at startup, never on the request path.
    pub(crate) fn new() -> Self {
        Self {
            fsrs: FSRS::new(&DEFAULT_PARAMETERS).expect("FSRS-7 defaults are valid"),
        }
    }

    /// Probability that the card is still remembered after `days`.
    ///
    /// An unreviewed card has no retrievability.
    pub(crate) fn retrievability(&self, memory: Option<&Memory>, days: f32) -> f32 {
        match memory {
            Some(memory) => self.fsrs.current_retrievability(to_state(memory), days),
            None => 0.0,
        }
    }

    /// Applies `rating` to the card and returns its new state and interval.
    pub(crate) fn next(
        &self,
        memory: Option<&Memory>,
        days: u32,
        rating: Rating,
    ) -> Result<Outcome, CardsError> {
        let states = self
            .fsrs
            .next_states(memory.map(to_state), DESIRED_RETENTION, days)
            .map_err(|error| CardsError::Internal(Box::new(error)))?;
        let item = match rating {
            Rating::Again => states.again,
            Rating::Hard => states.hard,
            Rating::Good => states.good,
            Rating::Easy => states.easy,
        };
        Ok(Outcome {
            memory: from_state(item.memory),
            interval_days: item.interval,
        })
    }
}

fn to_state(memory: &Memory) -> MemoryState {
    MemoryState {
        stability: memory.stability,
        difficulty: memory.difficulty,
        stability_fast: memory.stability_fast,
    }
}

fn from_state(state: MemoryState) -> Memory {
    Memory {
        stability: state.stability,
        difficulty: state.difficulty,
        stability_fast: state.stability_fast,
    }
}

#[cfg(test)]
mod tests {
    use fsrs::ModelVersion;

    use super::*;

    #[test]
    fn defaults_select_fsrs7() {
        assert_eq!(Scheduler::new().fsrs.version(), ModelVersion::Fsrs7);
    }

    #[test]
    fn new_cards_get_the_documented_v7_states() {
        let scheduler = Scheduler::new();
        let expected = [
            (Rating::Again, 0.1104, 6.1686, 0.08832, 3.8275626e-5),
            (Rating::Hard, 2.2395, 5.261278, 1.7916001, 0.5974598),
            (Rating::Good, 3.9221, 3.5307243, 3.13768, 4.7777247),
            (Rating::Easy, 11.7841, 1.0, 9.427279, 53.869392),
        ];
        for (rating, stability, difficulty, stability_fast, interval) in expected {
            let outcome = scheduler.next(None, 0, rating).unwrap();
            assert_close(outcome.memory.stability, stability);
            assert_close(outcome.memory.difficulty, difficulty);
            assert_close(outcome.memory.stability_fast, stability_fast);
            assert_close(outcome.interval_days, interval);
        }
    }

    #[test]
    fn unreviewed_cards_have_no_retrievability() {
        assert_eq!(Scheduler::new().retrievability(None, 10.0), 0.0);
    }

    #[test]
    fn retrievability_uses_both_stability_traces() {
        let scheduler = Scheduler::new();
        let slow_fast = Memory {
            stability: 3.0,
            difficulty: 5.0,
            stability_fast: 1.0,
        };
        let fast_fast = Memory {
            stability_fast: 3.0,
            ..slow_fast
        };
        let retrievability = scheduler.retrievability(Some(&slow_fast), 2.0);
        assert_ne!(
            retrievability,
            scheduler.retrievability(Some(&fast_fast), 2.0)
        );
        assert_eq!(
            retrievability,
            scheduler
                .fsrs
                .current_retrievability(to_state(&slow_fast), 2.0)
        );
    }

    #[test]
    fn reviewed_cards_follow_the_v7_states() {
        let scheduler = Scheduler::new();
        let memory = Memory {
            stability: 3.0,
            difficulty: 5.0,
            stability_fast: 1.0,
        };
        let expected = [
            (
                Rating::Again,
                0.9980674,
                8.952643,
                0.12698096,
                0.00035914147,
            ),
            (Rating::Hard, 6.1143794, 6.9766846, 61.67883, 3.6886613),
            (Rating::Good, 7.8677387, 4.9522996, 99.472626, 10.735112),
            (Rating::Easy, 7.8677387, 2.927915, 108.0299, 19.914032),
        ];
        for (rating, stability, difficulty, stability_fast, interval) in expected {
            let outcome = scheduler.next(Some(&memory), 2, rating).unwrap();
            assert_close(outcome.memory.stability, stability);
            assert_close(outcome.memory.difficulty, difficulty);
            assert_close(outcome.memory.stability_fast, stability_fast);
            assert_close(outcome.interval_days, interval);
        }
    }

    #[test]
    fn elapsed_days_floors_and_clamps() {
        let base = Utc::now();
        assert_eq!(elapsed_days(base, base - chrono::Duration::minutes(4)), 0);
        assert_eq!(elapsed_days(base, base + chrono::Duration::hours(23)), 0);
        assert_eq!(elapsed_days(base, base + chrono::Duration::hours(24)), 1);
        assert_eq!(elapsed_days(base, base + chrono::Duration::days(3)), 3);
    }

    fn assert_close(actual: f32, expected: f32) {
        let tolerance = expected.abs() * 1e-3 + 1e-6;
        assert!(
            (actual - expected).abs() <= tolerance,
            "{actual} is not close to {expected}"
        );
    }
}
