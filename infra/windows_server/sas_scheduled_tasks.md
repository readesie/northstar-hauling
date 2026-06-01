# Windows Server Infrastructure — North Star Hauling

## NS-SERVER-01 Setup Guide

### Minimum Spec (Owner-Operator Phase)
| Component | Minimum | Recommended |
|-----------|---------|-------------|
| CPU | 4-core | 8-core |
| RAM | 16 GB | 32 GB |
| OS Drive | 256 GB SSD | 512 GB SSD |
| Data Drive | 1 TB HDD | 2 TB HDD RAID-1 |
| OS | Windows Server 2019 Standard | Windows Server 2022 Standard |
| NIC | 1 GbE | 1 GbE (2x for redundancy) |

A refurbished Dell PowerEdge R440 or HPE ProLiant DL360 Gen10 (~$800–1,200 used)
is entirely sufficient for Phase 0–3. No need to over-invest.

---

## SQL Server Task Scheduler Configuration

### Job 1 — Fuel Card Ingest (05:00 AM Daily)
```
Name        : NS_FuelCardIngest
Program     : C:\Python312\python.exe
Arguments   : C:\NorthStar\Scripts\fuel_api_pull.py
Start In    : C:\NorthStar\Scripts
Run As      : svc_northstar (service account, Windows Auth)
Trigger     : Daily, 5:00 AM
On Failure  : Send email via SMTP (see ns_alert.ps1)
```

### Job 2 — Telematics Ingest (05:15 AM Daily)
```
Name        : NS_TelematicsIngest
Program     : C:\Python312\python.exe
Arguments   : C:\NorthStar\Scripts\telematics_ingest.py
Start In    : C:\NorthStar\Scripts
Run As      : svc_northstar
Trigger     : Daily, 5:15 AM
```

### Job 3 — SAS Master ETL (05:30 AM Daily)
```
Name        : NS_SAS_MasterETL
Program     : C:\SAS\SASFoundation\9.4\sas.exe
Arguments   : -sysin "C:\NorthStar\SAS\ns_master_etl.sas" -log "C:\NorthStar\Logs\sas_etl_%date%.log" -nologo -noterminal
Run As      : svc_northstar
Trigger     : Daily, 5:30 AM
Dependency  : Ideally chain after Job 2 completes (use task chaining or 15-min buffer)
```

### Job 4 — Invoice Generation (06:00 PM Daily)
```
Name        : NS_InvoiceGen
Program     : C:\Python312\python.exe
Arguments   : C:\NorthStar\Scripts\invoice_generator.py
Trigger     : Daily, 6:00 PM
```

---

## File Share Configuration

### Share Structure
```
\\NS-SERVER-01\
├── northstar\
│   ├── load_tickets\
│   │   ├── incoming\        ← drivers drop CSVs here
│   │   └── processed\       ← SAS moves files here after ingest
│   ├── reports\
│   │   ├── weekly\          ← SAS ODS PDF weekly reports
│   │   └── monthly\         ← Monthly P&L PDFs
│   └── invoices\            ← Python-generated customer invoices
```

### Share Permissions
| Share Path | Group | Permission |
|-----------|-------|-----------|
| `incoming\` | NS_Drivers | Read/Write |
| `incoming\` | svc_northstar | Full Control |
| `reports\` | NS_Office | Read |
| `reports\` | svc_northstar | Full Control |
| `invoices\` | NS_Office | Read/Write |

### PowerShell — Create Shares
```powershell
# Run as Administrator on NS-SERVER-01
New-SmbShare -Name "northstar" -Path "D:\NorthStar" -FullAccess "NS_Admins" `
    -ChangeAccess "NS_Office" -ReadAccess "NS_Drivers"

# Verify
Get-SmbShare -Name "northstar" | Select-Object Name, Path, Description
```

---

## Backup Strategy

### SQL Server — Automated Maintenance Plan
- **Full backup**: Sunday 11:00 PM → `D:\Backup\SQL\Full\`
- **Differential**: Mon–Sat 11:00 PM → `D:\Backup\SQL\Diff\`
- **Transaction log**: Every 4 hours (if Full Recovery model) → `D:\Backup\SQL\TLog\`
- **Retention**: 30 days local; weekly full copied to external USB or NAS

### File Backup (Robocopy scheduled task)
```batch
robocopy "D:\NorthStar" "E:\Backup\NorthStar" /MIR /LOG:"C:\NorthStar\Logs\backup_%date%.log"
```
Run nightly at 10:00 PM. Target `E:\` is a secondary drive or attached USB.

### SAS Libraries
SAS permanent libraries (`C:\NorthStar\Data\permanent\`) are included in the
Robocopy job above. No separate SAS backup needed.

---

## SQL Server Linked Server (Optional — for Power BI Gateway)

If Power BI Service is used instead of Power BI Desktop, configure a linked
server or On-Premises Data Gateway:

```sql
-- Power BI Gateway connects to this instance via ODBC
-- Data source name: NS_HAULING_PROD
-- Driver: SQL Server Native Client 11.0
-- Server: NS-SERVER-01
-- Database: ns_hauling
-- Auth: Windows Authentication (gateway service account)
```

---

## Service Account Setup

```powershell
# Create service account (run as Domain Admin or on standalone server)
New-LocalUser -Name "svc_northstar" `
    -Description "North Star Hauling ETL Service Account" `
    -PasswordNeverExpires $true `
    -UserMayNotChangePassword $true

# Add to required groups
Add-LocalGroupMember -Group "Users" -Member "svc_northstar"

# Grant "Log on as a service" right via secpol.msc or:
# Local Security Policy → Local Policies → User Rights Assignment
# → Log on as a service → Add svc_northstar
```

---

## Monitoring & Alerting

### Simple PowerShell Alert Script (ns_alert.ps1)
```powershell
param(
    [string]$Subject,
    [string]$Body
)
$smtp   = "smtp.gmail.com"
$port   = 587
$from   = "alerts@ns-hauling.com"
$to     = "owner@ns-hauling.com"
$cred   = Get-StoredCredential -Target "NS_SMTP"  # Windows Credential Manager

Send-MailMessage -SmtpServer $smtp -Port $port -UseSsl `
    -From $from -To $to -Subject $Subject -Body $Body `
    -Credential $cred
```

Attach `ns_alert.ps1` to Task Scheduler jobs under **Actions → On Failure**
to receive email when any ETL job fails.
