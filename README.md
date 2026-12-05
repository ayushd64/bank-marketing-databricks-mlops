# Bank Marketing Intelligence Platform — Databricks MLOps

**An end-to-end, educational ML and MLOps implementation on Databricks Free Edition.** This project combines a governed Delta Lakehouse, feature engineering, scikit-learn classification, MLflow tracking, Unity Catalog Model Registry, batch and online inference, Lakeflow orchestration, monitoring, AI/BI dashboards, and Genie analytics.

> **Project status:** Implemented and verified against a fixed historical dataset. This is **not** a live banking production system, a real-time customer-acquisition platform, or a demonstration of causal marketing uplift.

## Project at a glance

| Item | Result |
|---|---|
| Dataset | UCI Bank Marketing, `bank-full.csv`, semicolon-delimited |
| Historical records | **45,211** campaign-contact observations |
| Subscriptions (`y=yes`) | **5,289 (11.70%)** |
| Model input columns | 14 pre-contact features (40 columns after one-hot encoding) |
| Splits | Train **31,647** / validation **6,782** / test **6,782** |
| Selected estimator | `HistGradientBoostingClassifier` (`learning_rate=0.03`, `max_leaf_nodes=15`) |
| Held-out test Average Precision (PR-AUC summary) | **0.3887** |
| Held-out test ROC-AUC | **0.7309** |
| Test precision among highest-ranked 10% | **43.15%** (293 of 679 records) |
| Test lift at top 10% | **3.69×** vs 11.69% test-set prevalence |
| Operating classification threshold | **0.10**, chosen on validation using F2 |
| Registered model | `bank_marketing_ml.ml.bank_subscription_classifier` |
| Validated Champion | **Version 2** — same fitted estimator as v1, corrected probability-output signature |
| Orchestrated scoring | Six-task Lakeflow Job; **6,782** predictions and **679** priority records |
| Latest validated monitoring snapshot | **7/7 PASS**, zero configured threshold breaches |

### Business question

Can a bank **rank historical campaign records by their likelihood of a term-deposit subscription** using information available before contact? The model helps illustrate prioritization under a fixed calling budget. It **does not** estimate the incremental impact of contact, profit, ROI, or whether a customer would subscribe *because of* an additional call.

## Architecture

```text
UCI bank-full.csv (uploaded to Unity Catalog Volume)
                  |
           Bronze Delta table
                  |
           +------+----------------------+
           |                             |
  Notebook cleaning                 Lakeflow Declarative Pipeline
           |                             |
  Silver campaign_clean             managed Silver materialized view
           |                             |
  +--------+-----------+             managed Gold job summary
  |                    |                    |
Gold analytical      Feature table     Six-task Lakeflow Job
summaries            + labels + splits         |
  |                    |                validate Silver
Dashboard & Genie   scikit-learn training         |
                       |                     refresh features
                  MLflow experiment             |
                       |                   Champion batch scoring
                 UC Model Registry              |
                  Champion v2             validate predictions
                       |                     |
             +---------+---------+          monitor_model
             |                   |                |
        Online endpoint      Batch predictions   monitoring Delta table
             |                   |                |
      Probability output     SQL / dashboard   SQL alerts / dashboard
```

There are **two distinct Silver/Gold transformation paths**: exploratory notebook-created tables (`silver`/`gold`) and Lakeflow-managed materialized views (`pipeline_demo`). The recurring six-task Job refreshes the managed views, then rebuilds features and scores the **fixed historical test partition** using an already approved model. **Training and model registration are not automated by that Job.**

For a component-by-component explanation, see [Architecture](docs/architecture.md).

## Technology stack

- **Platform:** Databricks Free Edition; serverless compute; Unity Catalog; Delta Lake and Spark SQL
- **ETL:** PySpark notebooks, Lakeflow Spark Declarative Pipelines, data-quality expectations, Visual Data Prep
- **ML:** pandas, scikit-learn (Logistic Regression, Random Forest, Histogram Gradient Boosting), cross-validation and hyperparameter search
- **MLOps:** MLflow experiments and model artifacts, Unity Catalog Model Registry aliases, Model Serving, six-task Lakeflow Job
- **Monitoring:** prediction-quality checks, Population Stability Index (PSI), Total Variation Distance (TVD), Delta audit tables and a SQL Alert
- **Analytics / AI:** Databricks SQL, AI/BI dashboard, Genie Agent; optional AI Playground / Unity Gateway exploration

**Environment observed during the final audit:** Python 3.12.3, PySpark 4.2.0, scikit-learn 1.7.2, MLflow 3.12.0. These versions describe the validated workspace, not a complete dependency lockfile.

## Repository structure

```text
.
├── 00_environment_check.ipynb
├── 01_bronze_ingestion.ipynb
├── 02_data_quality/02_silver_cleaning.ipynb
├── 03_eda/03_gold_analytics.ipynb
├── 04_features/04_feature_engineering.ipynb
├── 05_training/05_model_training.ipynb
├── 06_registry/06_model_registry_and_evaluation.ipynb
├── 07_inference/07_batch_inference.ipynb
├── 08_monitoring/08_model_monitoring.ipynb
├── 09_workflows/                 # four operational notebooks
├── 10_final_audit/10_project_audit.ipynb
├── pipelines/
│   ├── bank_marketing_pipeline.py
│   └── bank_marketing_lakeflow.pipeline.yml
├── workflows/bank_marketing_mlops_workflow.job.yml
├── sql/                          # six analytical / monitoring queries
├── dashboards/bank_marketing_intelligence.lvdash.json
└── docs/
    ├── architecture.md
    ├── model_card.md
    └── runbook.md
```

The YAML files are **snapshots of an existing Databricks workspace configuration**, **not** a directly portable, independently tested Declarative Automation Bundle. Their absolute notebook/source paths and pipeline IDs must be adapted for a different workspace.

## Reproduce in a Databricks workspace

### Prerequisites

1. A Databricks workspace with Unity Catalog and permission to create catalogs/schemas/tables, Jobs and pipelines; a SQL warehouse for SQL queries and dashboards. Availability of online Model Serving and AI features depends on account permissions and quotas.
2. Access to the **UCI Bank Marketing** dataset: [original dataset](https://archive.ics.uci.edu/dataset/222/bank+marketing). Use the **`bank-full.csv`** variant, not `bank-additional-full.csv` or the 10% sample. Respect the dataset's attribution and terms.
3. A Git folder cloned from this repository, or notebooks imported into the workspace.

### One-time setup and training

1. Run `00_environment_check.ipynb` to create the catalog `bank_marketing_ml`, the `bronze` schema and volume `bank_marketing_ml.bronze.raw_files` (adapt permissions if needed).
2. Upload `bank-full.csv` to `/Volumes/bank_marketing_ml/bronze/raw_files/bank-full.csv`.
3. Run `01_bronze_ingestion.ipynb` to read the semicolon-delimited CSV and create `bank_marketing_ml.bronze.campaign_raw`.
4. Run `02_data_quality/02_silver_cleaning.ipynb`, then `03_eda/03_gold_analytics.ipynb`.
5. Run `04_features/04_feature_engineering.ipynb` to create 14 model inputs, labels and deterministic split assignments.
6. Run `05_training/05_model_training.ipynb` for cross-validation, limited tuning, validation analysis and MLflow logging.
7. Review `06_registry/06_model_registry_and_evaluation.ipynb` **before executing its registration cells**: registration creates versions and may update aliases. On a new workspace, version numbers and MLflow run/model IDs will differ. Evaluate the trained model without reusing the held-out test partition for further tuning.
8. If online serving is available, deploy an approved version and test the request contract; `07_inference/07_batch_inference.ipynb` performs independent historical batch scoring.

### Re-create orchestration and analytics

1. Create a Lakeflow declarative pipeline called `bank_marketing_lakeflow`, sourcing `pipelines/bank_marketing_pipeline.py`, output catalog `bank_marketing_ml`, schema `pipeline_demo`, triggered (not continuous), and serverless if available. **Do not use the exported YAML paths unchanged** on a different workspace.
2. Create/configure a Lakeflow Job based on the six-task dependency chain in `workflows/bank_marketing_mlops_workflow.job.yml`; update the pipeline ID, notebook paths and compute configuration to your workspace. For `batch_scoring`, `validate_predictions` and `monitor_model`, pass `job_run_id` as `{{job.run_id}}` (no extra quotes in the Databricks UI field).
3. Configure an approved `Champion` alias in Unity Catalog before scoring. Run the Job manually and check its task statuses and audit tables.
4. Open the six SQL files under `sql/` in SQL Editor. Import the `.lvdash.json` dashboard; rebind a SQL warehouse or credentials if necessary. Configure Genie and SQL Alert separately in the workspace—those UI objects are not fully recreated by the dashboard export.
5. Run `10_final_audit/10_project_audit.ipynb` for the reproducibility and integrity checks. The present audit notebook contains **snapshot-specific assertions**, including expected counts and Champion version `2`; adapt these for a newly reproduced environment only after verifying the new baseline.

**Safety for reruns:** Several setup notebooks use `overwrite`/`INSERT OVERWRITE`; rerunning them may replace historical tables or split assignments. Registration cells can create additional versions. Preserve your existing working environment and use a separate dev catalog/workspace for an independent rebuild.

## Validated tests

- Presence of **14 core Unity Catalog objects**, reconciliation of 45,211 records and 5,289 positive labels
- Split uniqueness and referential matching; Gold aggregations reconcile to the source
- Corrected Champion v2 model signature: `float64` probability tensor of shape `(N, 2)`
- Native scikit-learn, MLflow PyFunc and stored batch probabilities agree on tested records
- Six-task Job completed and latest verified scoring/monitoring used matching numeric Job run IDs
- Three invalid probability test cases rejected; seven monitoring checks passed

See [Model card](docs/model_card.md) for performance details and [Runbook](docs/runbook.md) for operational verification and troubleshooting.

## Limitations and responsible use

- A **retrospective proof-of-concept** with randomly split historical contact records, not unseen future campaigns or a true online customer stream
- The SHA-256 `record_id` uses the **entire historical row, including outcome and call fields**; it is a join key only, never a predictor. This is unsuitable as a production pre-contact customer ID.
- No unique customer identity, group-aware / prospective evaluation, causal uplift analysis, profit inputs, fairness validation, calibration study, enterprise SLAs, or production release governance
- Data drift compares random partitions of the same historical dataset; small drift does not establish future stability
- Unity Catalog PK constraints and Git YAML snapshots do not by themselves provide end-to-end enterprise controls or reproducible infrastructure deployment
- Age, occupation and other fields can create fairness and compliance risks. **Do not use this model to make actual financial or customer-eligibility decisions.**

## Reference

UCI Machine Learning Repository, *Bank Marketing*, dataset 222, DOI: [10.24432/C5K306](https://doi.org/10.24432/C5K306). The original dataset describes marketing calls by a Portuguese bank.

## License and attribution

Dataset license/terms belong to the original data publisher. No license for this repository's original code is declared yet; add one deliberately if you intend to permit reuse.
