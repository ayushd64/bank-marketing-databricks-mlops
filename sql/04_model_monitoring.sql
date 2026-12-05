
-- Bank Marketing: Latest monitoring results
-- Includes data-quality checks and drift metrics.

WITH latest_monitor AS (
    SELECT monitor_run_id
    FROM bank_marketing_ml.gold.model_monitoring_results
    GROUP BY monitor_run_id
    ORDER BY MAX(checked_at) DESC
    LIMIT 1
)

SELECT
    m.job_run_id,
    m.monitor_run_id,
    m.metric,
    m.metric_value,
    m.alert_threshold,
    m.status,
    m.checked_at
FROM bank_marketing_ml.gold.model_monitoring_results m
JOIN latest_monitor l
    ON m.monitor_run_id = l.monitor_run_id
ORDER BY m.metric;
