create table rate_limits (
    user_id      uuid        not null primary key,
    window_start timestamptz not null,
    count        integer     not null
);
