-- Supabase grants every new table in the public schema to `anon` and
-- `authenticated`, and PostgREST exposes the schema to both. Neither role is
-- used, so their grants are revoked. No policy is added: row level security
-- without one denies every role except the owner and roles with `BYPASSRLS`.
--
-- `_sqlx_migrations` is included because PostgREST exposes it too; `migrate`
-- therefore has to run as the table owner or a role with `BYPASSRLS`.
alter table categories       enable row level security;
alter table cards            enable row level security;
alter table card_reviews     enable row level security;
alter table rate_limits      enable row level security;
alter table _sqlx_migrations enable row level security;

-- The roles exist on Supabase but not in local or CI databases, so only the
-- roles that exist are revoked.
do $$
declare
    grantee text;
begin
    for grantee in
        select rolname from pg_roles where rolname in ('anon', 'authenticated')
    loop
        execute format('revoke all on all tables in schema public from %I', grantee);
    end loop;
end
$$;
