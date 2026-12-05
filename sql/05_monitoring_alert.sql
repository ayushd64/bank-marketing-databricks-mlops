
-- Bank Marketing: Monitoring alert condition
-- An alert should fire when alert_count > 0.

WITH latest_monitor AS (
    SELECT monitor_run_id
    FROM bank_marketing_ml.gold.model_monitoring_results
    GROUP BY monitor_run_id
    ORDER BY MAX(checked_at) DESC
    LIMIT 1
)

SELECT
    COUNT(*) AS alert_count
FROM bank_marketing_ml.gold.model_monitoring_results
WHERE monitor_run_id = (
    SELECT monitor_run_id FROM latest_monitor
)
AND status = 'ALERT';
