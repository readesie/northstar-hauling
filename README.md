# ⭐ North Star Hauling Analytics Platform

> *"You always know where you stand."*

**North Star Hauling Co.** — a fictional owner-operator dump truck and hauling service based in the Minneapolis–Saint Paul metro — built on the premise that a data-first small business can outmaneuver larger competitors through operational intelligence they don't have the skills to build.

This repository is a portfolio project demonstrating how 25+ years of data engineering, SAS programming, Windows Server administration, and marketing analytics can be re-applied to the operations of a physical-world small business. The fictional backstory: a senior data engineer makes a deliberate career pivot to owner-operator hauling, drives the first truck, builds the data infrastructure in parallel, and eventually scales to a small fleet — instrumentated from day one.

---

## 🏗️ The Business Scenario

| Phase | Description | Status (Fictional) |
|-------|-------------|-------------------|
| **Phase 0** | CDL training, first truck acquired, solo operator | ✅ Complete |
| **Phase 1** | Route 1 operational, manual tracking begins | ✅ Complete |
| **Phase 2** | Analytics platform built; SAS + Python + SQL pipeline live | ✅ Complete |
| **Phase 3** | Second truck + driver onboarded; fleet telematics integrated | 🔄 In Progress |
| **Phase 4** | Dashboard-driven bidding and customer CRM operational | 🗓️ Planned |

**Service area:** Western Twin Cities metro (Hennepin, Carver, Wright counties)  
**Materials hauled:** Construction aggregate, demolition debris, topsoil, road base, Class 5 gravel  
**Primary customers:** General contractors, HOAs, municipalities, landscapers

---

## 📁 Repository Structure

```
northstar-hauling/
│
├── README.md                        ← You are here
├── ARCHITECTURE.md                  ← System design and data flow
├── PHASES.md                        ← Build-out roadmap detail
│
├── sas/
│   ├── macros/
│   │   ├── ns_load_ticket.sas       ← Ingest daily load ticket CSVs
│   │   ├── ns_fuel_cost.sas         ← Per-truck fuel cost calculation
│   │   ├── ns_margin_report.sas     ← Job-level gross margin
│   │   └── ns_driver_scorecard.sas  ← Driver efficiency metrics
│   ├── reports/
│   │   ├── weekly_ops_summary.sas   ← ODS PDF weekly ops report
│   │   └── monthly_p_and_l.sas     ← Monthly P&L rollup
│   └── ns_master_etl.sas            ← Master ETL orchestration job
│
├── python/
│   ├── telematics_ingest.py         ← GPS/telematics API → staging
│   ├── fuel_api_pull.py             ← Fuel card transaction ingest
│   ├── route_optimizer.py           ← Job-sequencing optimizer
│   └── invoice_generator.py         ← PDF invoice generation
│
├── sql/
│   ├── schema/
│   │   ├── create_loads.sql         ← Load tickets table
│   │   ├── create_trucks.sql        ← Fleet registry
│   │   ├── create_jobs.sql          ← Job master
│   │   └── create_customers.sql     ← Customer CRM
│   └── queries/
│       ├── job_margin_by_customer.sql
│       ├── fuel_cost_per_mile.sql
│       └── utilization_by_truck.sql
│
├── dashboards/
│   ├── ops_dashboard.html           ← Single-page ops overview (offline-capable)
│   └── fleet_scorecard.html         ← Per-truck KPI scorecard
│
├── infra/
│   ├── windows_server/
│   │   ├── sas_scheduled_tasks.md   ← Task Scheduler setup for SAS ETL
│   │   ├── network_shares.md        ← File share config for load ticket drops
│   │   └── backup_strategy.md       ← SQL Server + SAS library backup
│   └── sql_server/
│       ├── maintenance_plan.md
│       └── linked_server_setup.md
│
└── data/
    └── sample/
        ├── load_tickets_sample.csv  ← Synthetic load ticket data
        ├── fuel_transactions_sample.csv
        └── jobs_master_sample.csv
```

---

## 🧰 Technology Stack

| Layer | Technology | Rationale |
|-------|-----------|-----------|
| **Analytical ETL** | SAS Base / SAS Macro Language | Deep existing expertise; reliable batch processing |
| **Operational scripting** | Python 3.x | Telematics APIs, invoice generation, route logic |
| **Relational store** | SQL Server (Express or Standard) | Windows Server native; familiar admin surface |
| **Reporting** | SAS ODS (PDF/HTML), Power BI | ODS for operational reports; PBI for executive dashboard |
| **Infrastructure** | Windows Server 2019/2022 | Existing admin expertise; small fleet doesn't require cloud |
| **Scheduling** | Windows Task Scheduler | Lightweight; integrates with SAS batch jobs |
| **Version control** | Git / GitHub | Portfolio visibility and change tracking |

---

## 📊 Key Metrics Tracked

### Operational
- Loads per truck per day
- Tons hauled per job
- Miles driven vs. billable miles
- Idle time percentage (via telematics)
- On-time delivery rate

### Financial
- Gross margin per job
- Fuel cost per mile (by truck)
- Revenue per truck per month
- Days sales outstanding (DSO) by customer

### Fleet Health
- Miles since last service (per truck)
- Maintenance cost per 1,000 miles
- Driver efficiency score (composite)

---

## 🗂️ Data Pipeline Overview

```
Load Ticket CSVs (manual/app drop)
         │
         ▼
[ns_load_ticket.sas] → SAS Work library → SAS permanent library (ns.loads)
         │
         ▼
[ns_margin_report.sas] → joins ns.loads + ns.jobs + ns.fuel_cost
         │
         ▼
[weekly_ops_summary.sas] → ODS PDF → \\server\reports\weekly\
         │
         ▼
SQL Server (via SAS ODBC libname) → Power BI refresh
```

Telematics and fuel card data flow independently through Python scripts into SQL Server staging tables, then are picked up by the SAS ETL on next scheduled run.

---

## 💡 Design Philosophy

> Most small hauling businesses run on gut feel, a spiral notebook, and QuickBooks.  
> North Star runs on the same discipline that kept enterprise data pipelines alive at 3am.

The competitive advantage isn't just having data — it's knowing *which* data answers *which* business questions, and building systems that surface answers automatically rather than requiring someone to go find them.

This project demonstrates that the transition from enterprise data engineering to owner-operator is not a downgrade. It's a **compression** — the same skills applied to a smaller surface area where you control every layer of the stack.

---

## 📎 Related Portfolio Repositories

| Repo | Description |
|------|-------------|
| [`sas-oda-python-bridge`](https://github.com/readesie/sas-oda-python-bridge) | SAS + Python interoperability across 5 modules |
| [`analytics-platform-migration-toolkit`](https://github.com/readesie/analytics-platform-migration-toolkit) | 54-task migration checklist, timeline, and documentation |
| `northstar-bank-campaign-analytics` | SAS marketing campaign analytics (fictional NS_ALG_BIZ_XSELL_2024Q3) |

---

## ⚠️ Disclaimer

North Star Hauling Co. is a **fictional business** created for portfolio demonstration purposes. All data is synthetic. Business names, customers, and financial figures are fabricated.

---

*Built by a data engineer who drives trucks and a trucker who writes SAS macros.*  
*Minneapolis–Saint Paul metro area.*
