create table categories (
    user_id uuid not null,
    name    text not null,
    primary key (user_id, name)
);

create unique index categories_user_lower_name_idx
    on categories (user_id, lower(name));

create table cards (
    id         uuid        not null,
    user_id    uuid        not null,
    body       text        not null,
    category   text        not null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    primary key (user_id, id),
    foreign key (user_id, category)
        references categories (user_id, name)
        on delete cascade
        on update cascade
);

create index cards_user_category_updated_idx
    on cards (user_id, category, updated_at desc, id desc);

create index cards_user_updated_idx
    on cards (user_id, updated_at desc, id desc);
