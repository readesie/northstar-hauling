/*=============================================================================
  NS_MASTER_ETL.SAS
  North Star Hauling Co. — Master ETL Orchestration Job
  
  Purpose : Orchestrates the full daily ETL sequence. Called by Windows
            Task Scheduler at 05:30 AM daily. Individual macros handle
            their own error logging; this job tracks overall run status.
            
  Schedule: Daily 05:30 AM (after Python ingest jobs complete at 05:15)
  Server  : NS-SERVER-01
  
  Author  : North Star Hauling Data Engineering
  Version : 1.0
  Updated : 2024-Q3
=============================================================================*/

/* ─── GLOBAL OPTIONS ────────────────────────────────────────────────────── */
options 
  nodate 
  nonumber 
  linesize  = 132
  pagesize  = 60
  mlogic 
  mprint
  symbolgen;

/* ─── LIBRARY ASSIGNMENTS ───────────────────────────────────────────────── */
%let ns_root   = C:\NorthStar\Data;
%let ns_log    = C:\NorthStar\Logs;
%let ns_rpt    = C:\NorthStar\Reports;
%let run_dt    = %sysfunc(today(), yymmddn8.);
%let run_ts    = %sysfunc(datetime(), datetime20.);

libname ns     "&ns_root.\permanent"  access=readwrite;
libname nsstg  "&ns_root.\staging"    access=readwrite;
libname nsarch "&ns_root.\archive"    access=readwrite;

/* ─── RUN LOG INITIALIZATION ────────────────────────────────────────────── */
filename runlog "&ns_log.\etl_master_&run_dt..log";

proc printto log=runlog new; run;

%put ============================================================;
%put  NORTH STAR HAULING — MASTER ETL JOB;
%put  Run Date   : &run_dt.;
%put  Run Time   : &run_ts.;
%put  SAS Version: &sysvlong.;
%put ============================================================;

/* ─── MACRO: ERROR CHECK ─────────────────────────────────────────────────── 
   After each step, check &syserr and abort if fatal error detected.        */
%macro ns_check_step(step_name=);
  %if &syserr. > 4 %then %do;
    %put ERROR: Step [&step_name.] failed with SYSERR=&syserr.. Aborting ETL.;
    %put ERROR: Check log: &ns_log.\etl_master_&run_dt..log;
    %abort cancel;
  %end;
  %else %if &syserr. = 4 %then %do;
    %put WARNING: Step [&step_name.] completed with warnings (SYSERR=4).;
  %end;
  %else %do;
    %put NOTE: Step [&step_name.] completed successfully.;
  %end;
%mend ns_check_step;

/* ─── STEP 1: LOAD TICKET INGEST ────────────────────────────────────────── */
%put --- Step 1: Load Ticket Ingest ---;
%include "&ns_root.\macros\ns_load_ticket.sas";
%ns_load_ticket(
  input_path = C:\NorthStar\Incoming\load_tickets\,
  out_lib    = ns,
  out_table  = loads,
  arch_lib   = nsarch
);
%ns_check_step(step_name=Load Ticket Ingest);

/* ─── STEP 2: FUEL COST CALCULATION ─────────────────────────────────────── */
%put --- Step 2: Fuel Cost Calculation ---;
%include "&ns_root.\macros\ns_fuel_cost.sas";
%ns_fuel_cost(
  fuel_lib   = nsstg,
  fuel_table = stg_fuel_txn,
  trip_lib   = nsstg,
  trip_table = stg_telematics,
  out_lib    = ns,
  out_table  = fuel_summary
);
%ns_check_step(step_name=Fuel Cost Calculation);

/* ─── STEP 3: MARGIN REPORT ──────────────────────────────────────────────── */
%put --- Step 3: Job Margin Calculation ---;
%include "&ns_root.\macros\ns_margin_report.sas";
%ns_margin_report(
  loads_lib    = ns,
  loads_table  = loads,
  jobs_lib     = ns,
  jobs_table   = jobs,
  fuel_lib     = ns,
  fuel_table   = fuel_summary,
  out_lib      = ns,
  out_table    = job_margin
);
%ns_check_step(step_name=Job Margin Calculation);

/* ─── STEP 4: DRIVER SCORECARD ───────────────────────────────────────────── */
%put --- Step 4: Driver Scorecard Update ---;
%include "&ns_root.\macros\ns_driver_scorecard.sas";
%ns_driver_scorecard(
  loads_lib    = ns,
  trips_lib    = nsstg,
  margin_lib   = ns,
  out_lib      = ns,
  out_table    = driver_scorecard,
  lookback_days= 30
);
%ns_check_step(step_name=Driver Scorecard);

/* ─── STEP 5: WEEKLY REPORT (MONDAYS ONLY) ────────────────────────────────  */
%let dow = %sysfunc(weekday(%sysfunc(today())));  /* 1=Sun, 2=Mon */
%if &dow. = 2 %then %do;
  %put --- Step 5: Weekly Ops Report (Monday run) ---;
  %include "&ns_root.\reports\weekly_ops_summary.sas";
  %ns_weekly_ops(
    report_path = &ns_rpt.\weekly\,
    report_date = &run_dt.
  );
  %ns_check_step(step_name=Weekly Ops Report);
%end;
%else %do;
  %put NOTE: Step 5 skipped — not Monday (DOW=&dow.).;
%end;

/* ─── STEP 6: MONTHLY REPORT (1ST OF MONTH ONLY) ───────────────────────── */
%let dom = %sysfunc(day(%sysfunc(today())));
%if &dom. = 1 %then %do;
  %put --- Step 6: Monthly P-and-L Report (1st of month run) ---;
  %include "&ns_root.\reports\monthly_p_and_l.sas";
  %ns_monthly_pl(
    report_path = &ns_rpt.\monthly\,
    report_date = &run_dt.
  );
  %ns_check_step(step_name=Monthly P-and-L Report);
%end;
%else %do;
  %put NOTE: Step 6 skipped — not 1st of month (DOM=&dom.).;
%end;

/* ─── ETL COMPLETE ───────────────────────────────────────────────────────── */
%put ============================================================;
%put  NORTH STAR HAULING — ETL COMPLETE;
%put  Completed : %sysfunc(datetime(), datetime20.);
%put ============================================================;

proc printto; run;  /* Restore log to default */
