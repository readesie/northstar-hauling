# ARCHITECTURE.md — North Star Hauling Analytics Platform

## System Overview

North Star Hauling's analytics platform is intentionally sized for a small owner-operator business running 1–5 trucks. The guiding constraint: **no cloud dependency required for day-to-day operations.** A Windows Server box in the office (or a NUC under the desk) runs everything. Cloud sync is a bonus, not a requirement.

---

## Infrastructure Topology

```
┌─────────────────────────────────────────────────────┐
│              NS-SERVER-01 (Windows Server 2022)     │
│                                                     │
│  ┌──────────────┐    ┌──────────────────────────┐   │
│  │  SAS 9.4     │    │  SQL Server Express/Std   │   │
│  │  Base + ODS  │◄──►│  ns_hauling database      │   │
│  │  Macro Lang  │    │  (ODBC LIBNAME)            │   │
│  └──────────────┘    └──────────────────────────┘   │
│          │                       ▲                  │
│          │  Task Scheduler       │                  │
│          │  (nightly ETL)        │                  │
│          ▼                       │                  │
│  ┌──────────────┐    ┌──────────────────────────┐   │
│  │  Python 3.x  │───►│  Staging Tables          │   │
│  │  - telematics│    │  - stg_telematics        │   │
│  │  - fuel API  │    │  - stg_fuel_txn          │   │
│  │  - invoicing │    │  - stg_load_tickets      │   │
│  └──────────────┘    └──────────────────────────┘   │
│                                                     │
│  ┌────────────────────────────────────────────┐     │
│  │  File Shares                               │     │
│  │  \\NS-SERVER-01\load_tickets\incoming\     │     │
│  │  \\NS-SERVER-01\reports\weekly\            │     │
│  │  \\NS-SERVER-01\reports\monthly\           │     │
│  │  \\NS-SERVER-01\invoices\                  │     │
│  └────────────────────────────────────────────┘     │
└─────────────────────────────────────────────────────┘
         │                          │
         ▼                          ▼
  [Driver tablets]           [Power BI Desktop]
  (CSV load ticket           (connects via ODBC
   drop via mapped           or .pbix file refresh)
   drive or app)
```

---

## Data Domains

### 1. Load Tickets
**Source:** Manual CSV entry or future mobile app drop  
**Grain:** One row per load (truck × job × timestamp)  
**Key fields:** truck_id, driver_id, job_id, material_type, tons, pickup_location, delivery_location, load_datetime  
**SAS table:** `ns.loads`

### 2. Jobs Master
**Source:** Manual entry at job creation  
**Grain:** One row per job/contract  
**Key fields:** job_id, customer_id, job_type, contracted_tons, contracted_rate, start_date, end_date  
**SAS table:** `ns.jobs`

### 3. Fuel Transactions
**Source:** Fuel card API (WEX, Comdata, or similar)  
**Grain:** One row per fuel fill  
**Key fields:** truck_id, fill_datetime, gallons, price_per_gallon, odometer, station_location  
**SQL staging:** `stg_fuel_txn` → `ns.fuel`

### 4. Telematics
**Source:** GPS/ELD provider API (Samsara, Motive, or similar)  
**Grain:** Position pings (compressed to trip summaries)  
**Key fields:** truck_id, trip_date, miles_driven, idle_minutes, max_speed, engine_hours  
**SQL staging:** `stg_telematics` → `ns.trips`

### 5. Customers
**Source:** Manual CRM entry  
**Grain:** One row per customer  
**Key fields:** customer_id, customer_name, customer_type, primary_contact, payment_terms  
**SQL table:** `ns.customers`

---

## ETL Schedule (Windows Task Scheduler)

| Job | Script | Schedule | Output |
|-----|--------|----------|--------|
| Fuel card ingest | `fuel_api_pull.py` | Daily 5:00 AM | `stg_fuel_txn` |
| Telematics ingest | `telematics_ingest.py` | Daily 5:15 AM | `stg_telematics` |
| Load ticket ingest | `ns_load_ticket.sas` | Daily 5:30 AM | `ns.loads` |
| Fuel cost calc | `ns_fuel_cost.sas` | Daily 5:45 AM | `ns.fuel_summary` |
| Margin report | `ns_margin_report.sas` | Daily 6:00 AM | `ns.job_margin` |
| Weekly ops report | `weekly_ops_summary.sas` | Monday 6:30 AM | PDF to reports share |
| Monthly P&L | `monthly_p_and_l.sas` | 1st of month 7:00 AM | PDF to reports share |

---

## Naming Conventions

- SAS libraries: `ns` (permanent), `work` (temp)
- SAS macro names: `ns_<verb>_<subject>` (e.g., `ns_load_ticket`, `ns_calc_margin`)
- SQL tables: `snake_case`, prefixed with domain (`stg_`, `ns_`)
- Python scripts: `snake_case`, purpose-named
- Report files: `YYYY-MM-DD_<report_name>.pdf`

---

## Security Posture (Small Business Appropriate)

- SQL Server: Windows Authentication only; service account for scheduled jobs
- File shares: read/write for driver accounts, read-only for reporting accounts
- Python API credentials: stored in environment variables, never in code
- GitHub: no credentials, no real customer data, no real financials — synthetic data only

---

## Future State (Phase 4+)

- Azure Blob Storage for telematics archive (cold tier)
- Power BI Service for mobile dashboard access from trucks
- SAS/Python pipeline for predictive maintenance scoring
- Customer portal (simple Flask app) for job status and invoice access
