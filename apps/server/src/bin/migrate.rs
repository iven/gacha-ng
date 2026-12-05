//! Applies embedded migrations to the database in `MIGRATE_DATABASE_URL`.

use gacha_server::{config::MigrateConfig, connect_options, init_tracing};
use sqlx::Connection;

#[tokio::main]
async fn main() {
    dotenvy::dotenv().ok();
    init_tracing();

    if let Err(err) = run().await {
        tracing::error!(%err, "migration failed");
        std::process::exit(1);
    }
}

async fn run() -> Result<(), Box<dyn std::error::Error>> {
    let config = MigrateConfig::from_env()?;
    let options = connect_options(config.database_url())?;
    let mut connection = sqlx::postgres::PgConnection::connect_with(&options).await?;
    sqlx::migrate!("./migrations").run(&mut connection).await?;
    tracing::info!("migrations applied");
    Ok(())
}
