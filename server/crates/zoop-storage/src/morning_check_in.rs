//! A voluntary morning journal entry belongs to the owner of the strap.
use crate::{PostgresStore, StorageError, StorageResult, StoreOperation};
use chrono::NaiveDate;

impl PostgresStore {
    /// Read just the morning answer from the private daily journal.
    /// # Errors
    /// Returns a storage error if the journal cannot be read.
    pub async fn morning_check_in(
        &self,
        device: &str,
        day: NaiveDate,
    ) -> StorageResult<Option<String>> {
        sqlx::query_scalar::<_, Option<String>>(
            "SELECT entries #>> '{morning_check_in,feeling}' FROM journal WHERE device_id=$1 AND day=$2",
        ).bind(device).bind(day).fetch_optional(self.pool()).await
        .map(Option::flatten).map_err(|e| StorageError::unavailable(StoreOperation::MorningInsights, e))
    }

    /// Save an answer atomically alongside other journal entries. A retry preserves its timestamp.
    /// # Errors
    /// Returns a storage error if the journal cannot be updated.
    pub async fn save_morning_check_in(
        &self,
        device: &str,
        day: NaiveDate,
        feeling: &str,
        timezone: &str,
    ) -> StorageResult<()> {
        sqlx::query(
            "INSERT INTO journal(device_id, day, entries)
             VALUES ($1,$2,jsonb_build_object('morning_check_in', jsonb_build_object(
               'feeling',$3::text,'timezone',$4::text,'reported_at',now())))
             ON CONFLICT(device_id,day) DO UPDATE SET entries=journal.entries || EXCLUDED.entries
             WHERE journal.entries #>> '{morning_check_in,feeling}' IS DISTINCT FROM $3",
        )
        .bind(device)
        .bind(day)
        .bind(feeling)
        .bind(timezone)
        .execute(self.pool())
        .await
        .map_err(|e| StorageError::unavailable(StoreOperation::MorningInsights, e))?;
        Ok(())
    }
}
