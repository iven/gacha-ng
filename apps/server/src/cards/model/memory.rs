//! Memory state of a card that has been reviewed.

/// FSRS memory state of a card that has been reviewed at least once.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Memory {
    /// Stability of the slow trace, in days.
    pub(crate) stability: f32,
    /// Difficulty, from 1 to 10.
    pub(crate) difficulty: f32,
    /// Fast stability trace, tracked independently since FSRS-7.
    pub(crate) stability_fast: f32,
}
