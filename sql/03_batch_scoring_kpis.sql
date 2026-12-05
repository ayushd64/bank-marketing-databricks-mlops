
-- Bank Marketing: Latest successful batch scoring
-- Uses the scoring Job audit to locate the latest run.

WITH latest_run AS (
    SELECT job_run_id
    FROM bank_marketing_ml.gold.job_scoring_audit
    WHERE status = 'PASSED'
      AND job_run_id RLIKE '^[0-9]+$'
    ORDER BY checked_at DESC
    LIMIT 1
)

SELECT
    p.job_run_id,
    COUNT(*) AS total_predictions,
    COUNT(DISTINCT p.record_id) AS unique_records,
    SUM(
        CASE WHEN p.top_10pct_priority
             THEN 1 ELSE 0 END
    ) AS high_priority_records,
    ROUND(100.0 * AVG(p.subscription_probability), 2)
        AS avg_predicted_probability_pct,
    MIN(p.subscription_probability) AS min_probability,
    MAX(p.subscription_probability) AS max_probability,
    MIN(p.model_version) AS model_version
FROM bank_marketing_ml.gold.campaign_job_predictions p
JOIN latest_run r
    ON p.job_run_id = r.job_run_id
GROUP BY p.job_run_id;
