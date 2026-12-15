//! Assembling and ordering the review queue.

use std::collections::HashMap;

use chrono::{DateTime, Utc};
use uuid::Uuid;

use super::model::Memory;
use super::scheduler::{SECONDS_PER_DAY, Scheduler};
use super::view::ScheduledCard;

/// Scheduling state of one card, as the queue reads it.
#[derive(Debug)]
pub(crate) struct SchedulingRow {
    pub(crate) id: Uuid,
    pub(crate) due: Option<DateTime<Utc>>,
    pub(crate) stability: Option<f32>,
    pub(crate) difficulty: Option<f32>,
    pub(crate) stability_fast: Option<f32>,
    pub(crate) last_seen: Option<DateTime<Utc>>,
    pub(crate) created_at: DateTime<Utc>,
}

impl SchedulingRow {
    /// Memory state of a reviewed card; the scheduling columns are written
    /// together, so either all three are set or none is.
    pub(crate) fn memory(&self) -> Option<Memory> {
        Memory::from_columns(self.stability, self.difficulty, self.stability_fast)
    }

    /// Time the retrieval estimate is measured from: the last time the card was
    /// shown or rated, or its creation for a card that was never rated.
    fn anchor(&self) -> DateTime<Utc> {
        self.last_seen.unwrap_or(self.created_at)
    }

    pub(crate) fn is_due(&self, now: DateTime<Utc>) -> bool {
        self.due.is_none_or(|due| due <= now)
    }
}

/// Counts behind the queue, counted by the database.
#[derive(Debug, Clone, Copy)]
pub(crate) struct QueueCounts {
    pub(crate) total: i64,
    pub(crate) due: i64,
    pub(crate) new: i64,
}

/// Body and category of one card of the page.
#[derive(Debug)]
pub(crate) struct QueueCard {
    pub(crate) id: Uuid,
    pub(crate) body: String,
    pub(crate) category: String,
}

/// Orders the due cards the database returned: the lower the estimated
/// retrievability, the earlier the card.
///
/// Unreviewed cards have `r = 0` and a null `last_seen` — the "next card"
/// action is only offered on cards that are not due — so they arrive in id
/// order and leave the due set only by being rated. Reviewed cards are ordered
/// by their retrieval estimate, which is already measured from `last_seen`.
///
/// Cards that are not due are ordered by the database (longest since last
/// shown first), so they are appended after this page rather than ranked here.
pub(crate) fn rank_due<'a>(
    rows: &'a [SchedulingRow],
    now: DateTime<Utc>,
    scheduler: &Scheduler,
    limit: i64,
) -> Vec<&'a SchedulingRow> {
    let mut keyed: Vec<(f32, &SchedulingRow)> = rows
        .iter()
        .map(|row| (retrievability(row, now, scheduler), row))
        .collect();
    keyed.sort_by(|(left_key, left_row), (right_key, right_row)| {
        left_key
            .total_cmp(right_key)
            .then(left_row.id.cmp(&right_row.id))
    });
    keyed
        .into_iter()
        .take(limit as usize)
        .map(|(_, row)| row)
        .collect()
}

/// Builds the page from the ranked rows and their bodies.
///
/// A card deleted between the ranking query and the body query has no body and
/// is left out.
pub(crate) fn assemble(
    ranked: &[&SchedulingRow],
    cards: Vec<QueueCard>,
    now: DateTime<Utc>,
) -> Vec<ScheduledCard> {
    let mut bodies: HashMap<Uuid, QueueCard> =
        cards.into_iter().map(|card| (card.id, card)).collect();
    ranked
        .iter()
        .filter_map(|row| {
            let card = bodies.remove(&row.id)?;
            Some(ScheduledCard {
                id: card.id,
                body: card.body,
                category: card.category,
                due: row.due,
                is_due: row.is_due(now),
            })
        })
        .collect()
}

/// Probability that the card is still remembered, from its last activity.
fn retrievability(row: &SchedulingRow, now: DateTime<Utc>, scheduler: &Scheduler) -> f32 {
    let days = elapsed_seconds(row.anchor(), now) / SECONDS_PER_DAY as f32;
    scheduler.retrievability(row.memory().as_ref(), days)
}

fn elapsed_seconds(from: DateTime<Utc>, to: DateTime<Utc>) -> f32 {
    (to - from).num_seconds().max(0) as f32
}

#[cfg(test)]
mod tests {
    use chrono::Duration;

    use super::*;

    fn row(
        id: u128,
        due: Option<DateTime<Utc>>,
        last_seen: Option<DateTime<Utc>>,
        rated: bool,
    ) -> SchedulingRow {
        SchedulingRow {
            id: Uuid::from_u128(id),
            due,
            stability: rated.then_some(3.0),
            difficulty: rated.then_some(5.0),
            stability_fast: rated.then_some(1.0),
            last_seen,
            created_at: Utc::now() - Duration::days(30),
        }
    }

    fn ids(rows: Vec<&SchedulingRow>) -> Vec<Uuid> {
        rows.into_iter().map(|row| row.id).collect()
    }

    #[test]
    fn unreviewed_cards_come_first_in_id_order() {
        let now = Utc::now();
        let rows = [
            row(3, None, None, false),
            row(1, None, None, false),
            row(
                2,
                Some(now - Duration::days(1)),
                Some(now - Duration::days(1)),
                true,
            ),
        ];
        assert_eq!(
            ids(rank_due(&rows, now, &Scheduler::new(), 10)),
            [Uuid::from_u128(1), Uuid::from_u128(3), Uuid::from_u128(2)]
        );
    }

    #[test]
    fn assemble_keeps_the_ranked_order_and_leaves_out_missing_cards() {
        let now = Utc::now();
        let rows = [row(1, None, None, false), row(2, None, None, false)];
        let ranked: Vec<&SchedulingRow> = vec![&rows[1], &rows[0]];
        let cards = vec![QueueCard {
            id: Uuid::from_u128(2),
            body: "second".into(),
            category: "default".into(),
        }];
        let page = assemble(&ranked, cards, now);
        assert_eq!(page.len(), 1);
        assert_eq!(page[0].id, Uuid::from_u128(2));
        assert!(page[0].is_due);
    }
}
