# Operations Runbook — Bank Marketing Databricks MLOps

## 1. Purpose and safety boundary

This runbook describes how to **inspect, execute, verify, and troubleshoot the already-configured historical demonstration** in Databricks Free Edition. It does **not** describe an approved live banking service. The current six-task Job scores the **same fixed historical test partition** and does not ingest new source data or retrain the model.

**Do not rerun the setup/training/registration notebooks casually**: some use Delta overwrites and registration steps create new model versions. Use a separate dev environment for fresh reproductions. Do not promote a new `Champion` or change a Model Serving endpoint without validation.

## 2. Objects and configurations

| Object | Location / name |
|---|---|
| Catalog | `bank_marketing_ml` |
| Bronze source | `bank_marketing_ml.bronze.campaign_raw` |
| Original cleaned Silver | `bank_marketing_ml.silver.campaign_clean` |
| Managed Silver input to Job | `bank_marketing_ml.pipeline_demo.campaign_clean_managed` |
| Managed job summary | `bank_marketing_ml.pipeline_demo.job_subscription_summary_managed` |
| Features / labels / splits | `gold.campaign_features`, `gold.campaign_labels`, `gold.campaign_splits` |
| Registered model | `bank_marketing_ml.ml.bank_subscription_classifier` |
| Scoring output | `bank_marketing_ml.gold.campaign_job_predictions` |
| Scoring audit | `bank_marketing_ml.gold.job_scoring_audit` |
| Monitoring output | `bank_marketing_ml.gold.model_monitoring_results` |
| Job | `bank_marketing_mlops_workflow` |
| Pipeline | `bank_marketing_lakeflow` |
| Git configuration snapshots | `workflows/bank_marketing_mlops_workflow.job.yml`, `pipelines/bank_marketing_lakeflow.pipeline.yml` |
| SQL checks | `sql/03_batch_scoring_kpis.sql` through `sql/06_historical_performance.sql` |

**Snapshot-specific expectations:** Bronze/Silver/features total **45,211** records, positives **5,289**, historical test batch **6,782** records, top 10% **679**, Champion **v2**, monitoring **7** rules. These hardcoded assertions are suitable for *this* fixed snapshot only.

## 3. Before a run (preflight)

1. Confirm the Bronze table and Lakeflow pipeline source exist. A workflow refresh does not load the CSV again.
2. Confirm the Unity Catalog model's `Champion` alias points to the intended registered version. The verified workspace used v2; do not assume a new workspace will use the same version number.
3. Confirm `gold.campaign_splits` exists and matches the currently expected historical feature keys. A feature refresh rejects unrecognized/missing record IDs.
4. Confirm the six tasks, their dependencies and compute settings in **Jobs & Pipelines → `bank_marketing_mlops_workflow`**. Ensure each of the last three notebook tasks receives `job_run_id` = `{{job.run_id}}` (plain UI value, no enclosing quotes or JSON wrapper).
5. Leave automatic scheduling disabled unless there is a concrete operational reason; otherwise the Job repeatedly scores the same records.

### One-time prerequisite SQL

```sql
SELECT COUNT(*) AS bronze_rows
FROM bank_marketing_ml.bronze.campaign_raw;

SELECT split, COUNT(*) AS n
FROM bank_marketing_ml.gold.campaign_splits
GROUP BY split ORDER BY split;
```

## 4. Run the workflow

Go to **Jobs & Pipelines → Jobs → bank_marketing_mlops_workflow → Run now**. Watch the execution graph in this order:

1. `refresh_lakeflow` — pipeline refresh
2. `validate_silver` — managed Silver record, label and rule checks
3. `refresh_features` — re-create feature and label data from managed Silver with key contract checks
4. `batch_scoring` — score test partition using `Champion`, merge output by (job run, record)
5. `validate_predictions` — reconcile against reference and upsert audit row
6. `monitor_model` — monitor this exact run's predictions, persist seven quality/drift metrics

All tasks must be **Succeeded** for the Job to be considered successful. Record the **numeric Job run ID** from the run page.

## 5. Post-run verification

### Latest valid scoring audit

```sql
SELECT job_run_id, records_scored, high_priority_records,
       ROUND(average_probability, 6) AS average_probability,
       model_version, status, checked_at
FROM bank_marketing_ml.gold.job_scoring_audit
WHERE job_run_id RLIKE '^[0-9]+$'
ORDER BY checked_at DESC
LIMIT 1;
```

On the fixed dataset expect **6,782** scored records, **679** priorities, model version **2**, `PASSED`, and average probability near **0.115427**.

### Match monitoring with the **same** Job run ID

Copy the numeric `job_run_id` from the prior result and replace the placeholder below:

```sql
SELECT job_run_id, monitor_run_id,
       COUNT(*) AS checks,
       SUM(CASE WHEN status = 'PASS' THEN 1 ELSE 0 END) AS passed,
       SUM(CASE WHEN status = 'ALERT' THEN 1 ELSE 0 END) AS alerts
FROM bank_marketing_ml.gold.model_monitoring_results
WHERE job_run_id = '<ACTUAL_NUMERIC_JOB_RUN_ID>'
GROUP BY job_run_id, monitor_run_id
ORDER BY monitor_run_id;
```

Expected for each *successful monitoring execution*: `checks=7`, `passed=7`, `alerts=0`. If a repaired monitoring task was executed multiple times, **more than one `monitor_run_id` can exist for the same Job run**; this is because monitoring uses append with a fresh UUID. Select the intended latest monitor execution for comparison rather than blindly summing all rows.

### Validate historical classification performance

Run `sql/06_historical_performance.sql`. On the recorded test cohort: **679** high-priority records, **293** actual subscribers in that group, **43.15%** Precision@Top10%, **3.69×** lift. This needs the historical labels; it is not a real-time production metric.

### Independent model integrity audit

Run `10_final_audit/10_project_audit.ipynb` only as a read-only validation of the fixed snapshot. It checks the required Unity Catalog objects, key reconciliation, Gold aggregations, Champion signature, stored-probability equivalence, monitoring checks and invalid probability tests.

## 6. Monitoring and alerts

Quality conditions: no duplicate scored IDs, probabilities finite and in [0,1], exactly 679 top-10% records for the fixed batch. Drift checks use PSI age/balance (investigation threshold **0.20**) and TVD job/housing (threshold **0.10**). Example observed metrics: age PSI **0.002737**, balance PSI **0.000639**, job TVD **0.016583**, housing TVD **0.000728**.

Open **Analytics → Alerts → bank_marketing_model_health** and check that the alert condition uses `sql/05_monitoring_alert.sql` (`alert_count > 0`) with an appropriate SQL warehouse and notification destination. A query returning zero confirms no configured breach in the latest monitor run; it does **not** by itself prove an email notification was delivered.

For investigation, compare metrics with reference/train data and verify data generation and feature semantics before considering retraining. This project's train-vs-test drift simulation cannot establish future operational stability.

## 7. Online inference test

Open the configured **Model Serving** endpoint for the registered model and use **Query endpoint**. Submit a `dataframe_records` request with **all 14 required input columns**; do not submit `record_id`, `y`, or `label` as predictors.

Example *historical demonstration* input:

```json
{
  "dataframe_records": [
    {
      "age": 33,
      "balance": 2,
      "previous": 0,
      "balance_signed_log": 1.0986122887,
      "has_negative_balance": 0,
      "had_previous_contact": 0,
      "job": "entrepreneur",
      "marital": "married",
      "education": "secondary",
      "default": "no",
      "housing": "yes",
      "loan": "yes",
      "poutcome": "unknown",
      "age_band": "30-39"
    }
  ]
}
```

The verified endpoint response for this example was approximately `[[0.9503985251, 0.0496014749]]`: class-0 probability then class-1 probability. The application—not the endpoint—compares the second value with the project's **0.10** classification threshold. Serving availability and endpoint names may vary by workspace; endpoint deployment is a separate action from assigning a `Champion` alias.

## 8. Failure diagnosis and safe recovery

| Symptom | Likely cause / safe action |
|---|---|
| `ValueError: Invalid job_run_id: '{{job_run_id}}'` | Unsupported literal reference. Use exactly `{{job.run_id}}` as the parameter value, not `{{job_run_id}}`, and avoid duplicate/conflicting job-level overrides. |
| ID stored with literal quotation marks | Remove extra quotes/braces from Job task input; require numeric `job_run_id` in new runs. Do not silently rewrite historical audit rows. |
| `monitor_model` finds no audit row | Verify `validate_predictions` succeeded and the three tasks received the **same** Job run ID. |
| `refresh_features` fails record-ID assertion | Source snapshot no longer matches saved splits; stop and review data/version contract. Do not bypass the assertion to force a successful run. |
| Pipeline shows ~1.9K unmet education expectations | `education='unknown'` is monitored (not dropped); check whether hard quality rules failed before treating it as an error. |
| Pipeline performs full recompute | Can be normal for materialized views; inspect run details before assuming failure. |
| Spark Connect logs `Effective usage policy` warnings | Diagnostic warnings are not proof of a failed Job. Judge by task status, exceptions and data checks. |
| Model loaded but serving probabilities fail schema check | Confirm using registered v2 with probability tensor signature `(N,2)`. |
| Endpoint unavailable / quota exhausted | Record Free Edition/permission limitation; batch scoring remains a separate demonstrated path. |
| Monitoring SQL has multiple results for one Job run | Monitoring appends a unique `monitor_run_id` per execution; select latest run or redesign to upsert for idempotent monitoring. |

### Repairing a failed run

Inspect **Run → failed task → Output** and locate the actual traceback. Correct the notebook or parameter configuration. Use **Repair run / Repair task** to rerun failed and downstream tasks when appropriate; verify whether a repair reused the original Job run ID and whether append-based monitoring has already written rows. For a parameter-change validation, a **new manual run** can be clearer.

## 9. Model changes and rollback (controlled process)

1. Train/tune on training data, choose thresholds on validation; reserve a valid held-out or prospective set for approval.
2. Log a **new** artifact and register a **new** version; never overwrite a prior model artifact.
3. Verify input/output signature, preprocessing, inference parity, historical evaluation and relevant fairness/calibration checks before promotion.
4. Set `Candidate` for review. Move `Champion` only after explicit project approval and record the decision.
5. Update the serving endpoint's **served model version** separately; changing an alias alone does not guarantee the running endpoint changes.
6. If rollback is needed, revert to a previously validated model version, verify endpoint configuration and run inference checks. Don't assume past versions or artifacts still exist without confirming retention/access.

The original `06_registry` notebook contains registration and alias-setting cells. **Do not rerun it in full without reviewing the consequences**, because it may create additional versions and alter aliases.

## 10. Source control and reproducibility boundaries

- The repository contains notebook source, a Lakeflow Python file, Job and pipeline YAML **snapshots**, a dashboard draft export, and SQL statements.
- Existing YAML refers to the development workspace's absolute notebook paths and pipeline ID; it is **not** a portable, tested deployment bundle. Rebind resources and paths before using elsewhere.
- Dashboards and Genie/Alert objects can require manual warehouse, permission, schedule and publication configuration after import.
- Git stores code/configuration; Delta tables, MLflow artifacts, endpoints, secret values, and execution history remain in Databricks.
- Inspect notebook `.ipynb` outputs before making the repository public. Do not commit tokens, credentials, customer personal data, or large generated model artifacts.

## 11. Operator handoff checklist

- [ ] Required catalog objects and volume exist
- [ ] Expected Champion model/signature confirmed
- [ ] Task parameters use `{{job.run_id}}` and six-task dependencies are intact
- [ ] Full Job succeeded; record Job run ID
- [ ] Scoring audit: 6,782, 679, v2, `PASSED`
- [ ] Monitoring for same ID: seven passes, zero alerts (unless deliberately testing drift)
- [ ] Dashboard queries and SQL Alert condition checked
- [ ] Changes recorded in Git; no secrets or sensitive notebook outputs pushed
