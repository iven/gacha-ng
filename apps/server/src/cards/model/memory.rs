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

impl Memory {
    /// Builds the memory state from the three scheduling columns.
    ///
    /// They are written together and left null together, so a card whose
    /// columns are not all set has no memory state.
    pub(crate) fn from_columns(
        stability: Option<f32>,
        difficulty: Option<f32>,
        stability_fast: Option<f32>,
    ) -> Option<Self> {
        Some(Self {
            stability: stability?,
            difficulty: difficulty?,
            stability_fast: stability_fast?,
        })
    }
}
