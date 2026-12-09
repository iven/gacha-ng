-- Review scheduling state of a card.
--
-- The five scheduling columns are written together and left null together:
-- they stay null until the first real review, so `due is null` means "never
-- reviewed". `last_seen` is the latest time the card was shown or rated; a
-- review and "next card" both write it. `last_reviewed_at` is the latest real
-- rating time and is written only together with the scheduling columns.
alter table cards
    add column due              timestamptz,
    add column stability        real,
    add column difficulty       real,
    add column stability_fast   real,
    add column last_seen        timestamptz,
    add column last_reviewed_at timestamptz;

alter table cards add constraint cards_scheduling_all_or_nothing
    check (num_nulls(due, stability, difficulty, stability_fast, last_reviewed_at) in (0, 5));

-- One row per accepted review. `(user_id, review_id)` makes a retry idempotent;
-- the card must belong to the same user.
create table card_reviews (
    user_id     uuid        not null,
    review_id   uuid        not null,
    card_id     uuid        not null,
    rating      smallint    not null check (rating between 1 and 4),
    reviewed_at timestamptz not null,
    primary key (user_id, review_id),
    foreign key (user_id, card_id) references cards (user_id, id) on delete cascade
);

-- Serves the "latest review of this card" lookup.
create index card_reviews_user_card_reviewed_idx
    on card_reviews (user_id, card_id, reviewed_at desc);
