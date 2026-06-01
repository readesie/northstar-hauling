# PHASES.md — North Star Hauling Build-Out Roadmap

## Phase 0: CDL and First Truck (Pre-Analytics)

**Duration:** ~6 months  
**Goal:** Get licensed, acquire truck, establish first customer relationships

### Milestones
- [ ] CDL Class A obtained
- [ ] First truck acquired (used tri-axle dump, ~$80–120K)
- [ ] DOT number registered, IFTA account opened
- [ ] Commercial auto and cargo insurance in place
- [ ] First 3 customers under verbal or written agreement
- [ ] Paper load tickets and mileage log started (analog is fine here)

### Data Engineering Parallel Work
- Set up NS-SERVER-01 (even a repurposed workstation works)
- Install SQL Server Express (free tier sufficient for Phase 0–2)
- Stand up Git repo — this one
- Begin schema design even before first load is run

---

## Phase 1: Solo Operator, Manual Data Entry

**Duration:** Months 6–12  
**Goal:** Operational rhythm established; data flowing into the system

### Milestones
- [ ] Load ticket CSV template finalized and in daily use
- [ ] `ns_load_ticket.sas` ingesting daily CSVs without error
- [ ] Fuel card account open (WEX or Comdata); API access requested
- [ ] First weekly ops report generated and actually read
- [ ] Gross margin calculated on first 10 jobs; baseline established

### Key Metrics Targets (Phase 1)
| Metric | Target |
|--------|--------|
| Loads per day | 6–8 |
| Gross margin per ton | > $4.50 |
| Fuel cost % of revenue | < 22% |
| Invoice-to-payment days | < 30 |

### Pain Points to Document
- Which customers pay late? (feeding Phase 4 CRM scoring)
- Which job types are most profitable per hour?
- What's actual vs. estimated tons per load?

---

## Phase 2: Analytics Platform Live

**Duration:** Months 10–18  
**Goal:** Full pipeline operational; decisions driven by data, not gut

### Milestones
- [ ] All ETL jobs running on Task Scheduler without intervention
- [ ] Telematics integrated (Samsara or Motive API)
- [ ] Fuel cost per mile tracked per-truck
- [ ] Weekly PDF report delivered to \\NS-SERVER-01\reports\ automatically
- [ ] Power BI dashboard connected and refreshing
- [ ] Driver scorecard macro written (even if you're the only driver)

### Analytical Deliverables
1. **Job Margin Analysis** — which job types, materials, and customers generate the best margin
2. **Fuel Efficiency Baseline** — establish per-truck MPG norms to flag degradation
3. **Route Efficiency** — actual miles vs. optimal miles for recurring jobs
4. **Maintenance Forecasting** — mileage-based service due dates with 2-week lookahead

---

## Phase 3: Second Truck and First Hired Driver

**Duration:** Months 18–30  
**Goal:** Scale while maintaining margin; fleet management begins in earnest

### Milestones
- [ ] Second truck acquired
- [ ] First driver hired and onboarded
- [ ] `ns_driver_scorecard.sas` generating comparative metrics
- [ ] Driver tablet/phone setup for digital load ticket entry
- [ ] Insurance and IFTA reporting updated for two trucks

### New Analytics Needs
- **Driver comparison:** Your efficiency vs. hired driver — where are the gaps?
- **Fleet utilization:** Are both trucks generating revenue on the same days?
- **Maintenance cost divergence:** Which truck is cheaper to operate per mile?
- **Labor cost integration:** Driver pay into job-level margin calculations

---

## Phase 4: Bidding Intelligence and Customer CRM

**Duration:** Months 28–42  
**Goal:** Win better jobs; drop unprofitable customers; bid with confidence

### Milestones
- [ ] Historical job data sufficient to model expected margin by job type
- [ ] Customer scoring model: payment history + volume + margin
- [ ] Bid template with auto-populated cost assumptions
- [ ] "Walk-away rate" calculator — minimum acceptable rate per ton by material

### The Data Engineering Moat
At this phase, North Star can answer questions that competitors cannot:
- "If we take this job at $X/ton, what's our margin given current fuel prices?"
- "Customer A always pays late — what's the true cost of their DSO?"
- "Which recurring contract is worth renewing vs. repricing vs. dropping?"
- "Do we have utilization capacity to take a new municipal contract?"

---

## Phase 5: Regional Operator (Optional)

**Duration:** Year 4+  
**Goal:** 5–8 trucks; move from operator to owner

### Considerations
- At 5+ trucks, move SQL Server Express → Standard (or Azure SQL)
- Consider SAS Viya or transition more analytics to Python/Databricks
- Fleet management system integration (TMW, Omnitracs)
- Subcontractor network management
- Possible acquisition of smaller competitors

---

*This roadmap is a living document. Update it as the business evolves.*
