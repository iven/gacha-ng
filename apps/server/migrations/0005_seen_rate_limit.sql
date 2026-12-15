-- A second fixed window on the same counter row.
--
-- "Seen" and writes are limited separately: showing a card is much cheaper than
-- writing one, so a user refreshing the queue must not eat the write budget.
-- The columns are added to the existing row rather than to a second table, so
-- the deploy is a plain expand: a running old version keeps updating
-- `window_start` and `count` and leaves the new columns at their defaults.
--
-- A null `seen_window_start` means no seen window has been opened yet, so the
-- first request of a user opens one; the default 0 of `seen_count` is only ever
-- read together with a matching window start.
alter table rate_limits
    add column seen_window_start timestamptz,
    add column seen_count        integer not null default 0;

-- `last_seen` is the latest rating of the card, or the latest "next card" on
-- it. Being part of a queue page is not recorded: the user may not have looked
-- at the card at all, and "next card" is the action that says they did.
comment on column cards.last_seen is
    'Latest rating or "next card" on the card; a queue response does not update it.';

-- The queue fills a page that has too few due cards with the cards waited
-- longest since they were last shown, and that order is this index's order, so
-- the database reads only the page it returns instead of sorting the user's
-- cards. `created_at` stands in for a card that was never shown.
create index cards_user_last_seen_idx
    on cards (user_id, coalesce(last_seen, created_at), id);
