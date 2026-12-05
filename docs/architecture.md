# Architecture and Data Contracts

## 1. Scope

The Bank Marketing Intelligence Platform is a Databricks Free Edition reference implementation illustrating how lakehouse ETL, model development, MLflow, online/batch inference, orchestration, monitoring, dashboards, and natural-language analytics connect. It operates on the **45,211-record historical UCI `bank-full.csv` dataset**. It is not wired to a continuously arriving bank feed.

## 2. Data movement and transformation paths

```text
Volume: /Volumes/bank_marketing_ml/bronze/raw_files/bank-full.csv
                        |
          bronze.campaign_raw (Delta)
                        |
             +----------+-----------+
             |                      |
Notebook Silver cleaning      Lakeflow declarative pipeline
             |                      |
silver.campaign_clean         pipeline_demo.campaign_clean_managed (MV)
             |                      |
 +-----------+---------+        pipeline_demo.job_subscription_summary_managed (MV)
 |                     |                |
Gold analytics       gold.campaign_features    Lakeflow Job: refresh/validate/features/score/validate/monitor
summaries            gold.campaign_labels
                    gold.campaign_splits
                           |
                   scikit-learn training (manual)
                           |
                       MLflow run
                           |
                    UC model registry
                    Champion alias (v2)
                           |
             +-------------+------------------+
             |                                |
       Model Serving endpoint          Historical batch scoring
       (two class probabilities)       (fixed test partition)
                                             |
                                   gold.campaign_job_predictions
                                             |
                                   gold.job_scoring_audit
                                             |
                                   gold.model_monitoring_results
                                             |
                                    SQL alert and dashboard
```

**Important:** The Lakeflow Job's `refresh_features` notebook reads the *managed* Silver materialized view. The original `04_feature_engineering` notebook reads the notebook-created `silver.campaign_clean`. Both represent the same fixed historical dataset and the final audit reconciled the contract; they are not a single automatically generated graph.

## 3. Ingestion and Medallion design

| Zone/object | Purpose | Implementation |
|---|---|---|
| `bronze.raw_files` volume | Landing area for raw `bank-full.csv` | Unity Catalog Volume |
| `bronze.campaign_raw` | Raw rows plus `ingested_at`, `source_file` | PySpark `spark.read.csv(header=true, delimiter=';', inferSchema=false)` followed by Delta write |
| `silver.campaign_clean` | Cleaned and type-cast data plus `label` | Notebook transformation; invalid records blocked by explicit checks; 45,211 rows |
| `silver.quality_report` | Rule-level quality audit | Delta append from Silver cleaning notebook |
| `gold.segment_subscription_summary` | Seven segment dimensions | Spark aggregation from Silver |
| `gold.age_group_summary` | Subscription by age group | Spark SQL |
| `gold.campaign_attempt_summary` | Subscription by current campaign attempt bucket | Spark SQL |
| `pipeline_demo.campaign_clean_managed` | Lakeflow-managed Silver view | Declarative materialized view with data-quality expectations |
| `pipeline_demo.job_subscription_summary_managed` | Lakeflow-managed job-level Gold view | Declarative materialized view consuming managed Silver |

Both original and managed outputs were checked against the fixed historical record total of **45,211** and subscription total of **5,289**. All seven original segment aggregations plus age, attempt, and managed job summaries reconciled in the final audit.

### Lakeflow quality semantics

`pipelines/bank_marketing_pipeline.py` uses `pyspark.pipelines`:

- `@dp.expect_all_or_fail(QUALITY_RULES)` blocks invalid source values (such as invalid target labels or age range) from producing a successful pipeline update.
- `@dp.expect('education_available', "education <> 'unknown'")` *monitors* unknown education categories without dropping them. On this snapshot, **1,857** historical rows have unknown education; this is expected and does not imply the refresh failed.
- The two outputs are **materialized views**; the observed pipeline refresh used a full recompute. Incremental refresh is not guaranteed for every plan or transformation.

`pipelines/bank_marketing_lakeflow.pipeline.yml` is an exported **workspace-specific settings snapshot**, including absolute source paths, `pipeline_demo` target schema, serverless mode, and noncontinuous updates. Adapt paths and settings when reproducing elsewhere.

## 4. Features, labels and split contracts

- **Target:** `y='yes'` is mapped to `label=1`; `no` to `0`.
- **Model inputs:** 14 columns; numeric `age`, `balance`, `previous`, `balance_signed_log`, `has_negative_balance`, `had_previous_contact`; categorical `job`, `marital`, `education`, `default`, `housing`, `loan`, `poutcome`, `age_band`.
- **Engineered features:** `age_band`; signed-log balance; negative-balance flag; had-previous-contact flag.
- **Excluded from training:** current call duration, current contact method, contact day/month, current campaign contact count, `pdays` under the defined prediction timing, target (`y`, `label`), and `record_id`.
- **Key:** `record_id` is a SHA-256 hash of the 17 original source fields, including post-contact outcome information. It supports historical row reconciliation only; **never use as a predictor or as a live pre-contact identifier**.
- **Storage:** `gold.campaign_features` (informational Unity Catalog primary-key constraint), `gold.campaign_labels`, and `gold.campaign_splits`.
- **Partitioning:** stratified, random seed 42, **31,647 train / 6,782 validation / 6,782 test**. Record uniqueness is checked in code because primary-key declarations are not a substitute for enforcing uniqueness.
- **Preprocessing:** scikit-learn `ColumnTransformer` — numeric median imputation and scaling; categorical most-frequent imputation and one-hot encoding with unknown-category support. This is fitted inside the estimator pipeline and independently in CV folds, avoiding preprocessing leakage across folds.

## 5. Model development and Registry

The manual training notebook compares Logistic Regression, Random Forest, and HistGradientBoosting with three-fold stratified cross-validation, using **Average Precision** as the primary ranking metric. A limited randomized hyperparameter search selects the tuned HistGradientBoosting configuration. A validation threshold grid selects **0.10** using F2; top-10% selection is a separate budget-constrained ranking rule.

MLflow persists the preprocessing-plus-classifier artifact and metrics. The model is registered in Unity Catalog as:

`bank_marketing_ml.ml.bank_subscription_classifier`

**Version 1** had an inconsistent generic output signature; **Version 2** repackaged the *same trained estimator* with a probability-output signature `float64` tensor shape `(N, 2)`. The project-approval alias `Champion` points to v2 in the verified environment. No retuning or retraining occurred when creating v2. The final audit verifies that native scikit-learn, MLflow PyFunc, and persisted predictions match.

The sklearn estimator is trained via manually materialized pandas data, not through a fully integrated Feature Engineering lookup-based training set. Consequently, automated feature-to-model lineage is not guaranteed.

## 6. Online and batch inference

- **Online:** A Databricks model-serving endpoint successfully accepted `dataframe_records` JSON with the 14 input fields and returned a **two-probability vector** (non-subscription, subscription). A sample matched native predictions exactly.
- **Batch:** `07_batch_inference` scores the 6,782 historical test records and writes `gold.campaign_batch_predictions` as an independent reference table.
- **Orchestrated:** `09_job_batch_scoring` scores the same fixed test partition via `models:/...@Champion` and writes `gold.campaign_job_predictions` with a numeric `job_run_id`, record ID, probability, class at 0.10, top-10% flag, model version, batch ID and scoring time.
- **Per-run upsert:** scoring uses Delta `MERGE` on (`job_run_id`, `record_id`); the validation-audit task similarly upserts per `job_run_id`.
- **Model aliases vs deployed serving:** moving a `Champion` alias does not automatically reconfigure an already deployed endpoint to a different model version.

## 7. Orchestration: six tasks

The verified Job is named `bank_marketing_mlops_workflow`:

1. `refresh_lakeflow` — refresh declarative materialized views from existing Bronze.
2. `validate_silver` — verify the managed Silver view and expected fixed-snapshot counts.
3. `refresh_features` — rebuild governed features/labels from managed Silver; reject unseen or missing historical record keys relative to persisted splits.
4. `batch_scoring` — load Champion and score test partition; upsert batch predictions.
5. `validate_predictions` — reconcile counts, probability limits, top-10% flags, model version and independent reference probabilities; upsert audit row.
6. `monitor_model` — calculate data quality and drift metrics for **the same** numeric Job run ID.

The notebook tasks run on serverless compute; the pipeline task uses its separate pipeline configuration. All three scoring/monitoring notebook parameters use the dynamic value `{{job.run_id}}` (without literal enclosing quotes in UI fields). The final verified run recorded 6,782 predictions, 679 priorities, Champion v2, 7 monitoring passes and matching run IDs.

**Not included:** automated retraining, automatic model approval/promotion, raw-data ingestion in this six-task Job, or a live stream of new unlabeled customers.

## 8. Monitoring, SQL and business interfaces

- **Quality:** zero duplicate IDs, no invalid/missing probabilities, exact top-10% count.
- **Drift simulation:** reference training partition versus historical test/scoring partition, PSI (`age`, signed-log `balance`) and TVD (`job`, `housing`). Example observed values: age PSI **0.002737**, balance PSI **0.000639**, job TVD **0.016583**, housing TVD **0.000728**. The educational investigation thresholds are PSI **0.20**, TVD **0.10**; they are not universal drift thresholds.
- **Persistence:** monitoring rows in `gold.model_monitoring_results`, with `monitor_run_id` and `job_run_id`. Each monitoring execution **appends** rows with a fresh `monitor_run_id`; rerunning monitoring for the same Job run does not automatically deduplicate them.
- **Alert:** a SQL query (`sql/05_monitoring_alert.sql`) counts `ALERT` rows from the latest monitor run, with condition `alert_count > 0`.
- **BI:** `dashboards/bank_marketing_intelligence.lvdash.json` contains the two-page dashboard draft. SQL datasets refer to Unity Catalog objects, and the live dashboard may need SQL-warehouse reconfiguration after import.
- **Genie:** the Genie Agent answers curated factual SQL questions; ambiguous questions such as profit maximization require safeguards. The original agent's workspace configuration is not completely represented by the dashboard export.

## 9. Governance, security and lineage boundaries

Unity Catalog controls table and model access and captures supported lineage. The team reviewed lineage in the workspace. The logical architecture in this document is broader than any automatic lineage graph: manual pandas transformations and independently configured AI components may not appear as continuous lineage edges.

Exported Job and pipeline YAML reference a **specific existing workspace** (absolute `/Workspace/...` paths and pipeline IDs). Treat them as configuration references, not a verified portable deployment. A future extension could implement parameterized Databricks Declarative Automation Bundles, tests/CI and environment-specific deployments.

## 10. Production gaps

Real adoption would need stable customer/contact IDs independent of outcomes, incremental ingestion, schema evolution, prospective time-aware/customer-group evaluation, secure feature generation for new unlabeled records, calibration and fairness review, true label-lag monitoring, approved promotion gates, CI/CD, run retries with exactly-once monitoring semantics, privacy safeguards, audit retention and service-level objectives.
