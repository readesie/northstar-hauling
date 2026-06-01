/*=============================================================================
  NS_DRIVER_SCORECARD.SAS — Macro: %ns_driver_scorecard
  North Star Hauling Co.
  
  Purpose : Calculates a rolling composite driver efficiency score for each
            active driver. Combines load volume, fuel efficiency, idle time,
            and gross margin contribution into a single scored summary.
            
            Designed for 1–5 drivers. At solo-operator phase, this serves
            as a personal performance baseline. At fleet phase, enables
            fair driver comparison and incentive-pay calculation.
            
  Scoring Components (100 points total):
    - Loads per shift day       : 25 pts  (vs. fleet average)
    - Fuel efficiency (MPG)     : 25 pts  (vs. truck baseline)
    - Idle time %               : 20 pts  (lower = better)
    - Gross margin contribution : 30 pts  (vs. fleet average per load)
    
  Parameters:
    loads_lib      - Library containing ns.loads
    trips_lib      - Library containing telematics trip summaries
    margin_lib     - Library containing ns.job_margin
    out_lib        - Output library
    out_table      - Output table name (default: driver_scorecard)
    lookback_days  - Rolling window in days (default: 30)
=============================================================================*/

%macro ns_driver_scorecard(
  loads_lib     = ns,
  trips_lib     = nsstg,
  margin_lib    = ns,
  out_lib       = ns,
  out_table     = driver_scorecard,
  lookback_days = 30
);

  %put NOTE: [ns_driver_scorecard] Begin — lookback &lookback_days. days;
  %let cutoff_dt = %eval(%sysfunc(today()) - &lookback_days.);

  /* ── Step 1: Load volume summary by driver ── */
  proc sql;
    create table work.drv_loads as
    select
      driver_id,
      count(distinct datepart(load_dttm))    as shift_days,
      count(*)                                as total_loads,
      sum(tons)                               as total_tons,
      calculated total_loads / 
        max(calculated shift_days, 1)         as loads_per_day,
      sum(tons) / 
        max(calculated shift_days, 1)         as tons_per_day
    from &loads_lib..loads
    where datepart(load_dttm) >= &cutoff_dt.
      and not missing(driver_id)
    group by driver_id;
  quit;

  /* ── Step 2: Fuel/telematics summary by driver ── */
  /* Note: trips table joins on truck_id; driver assigned via loads */
  proc sql;
    create table work.drv_trips as
    select
      l.driver_id,
      sum(t.miles_driven)                    as total_miles,
      sum(t.idle_minutes)                    as total_idle_min,
      sum(t.engine_hours) * 60               as total_engine_min,
      calculated total_idle_min / 
        max(calculated total_engine_min, 1) * 100 as idle_pct
    from &trips_lib..stg_telematics t
    inner join &loads_lib..loads l
      on t.truck_id = l.truck_id
      and t.trip_date = datepart(l.load_dttm)
    where t.trip_date >= &cutoff_dt.
    group by l.driver_id;
  quit;

  /* ── Step 3: Fuel efficiency — gallons driven on driver's shifts ── */
  proc sql;
    create table work.drv_fuel as
    select
      l.driver_id,
      sum(f.gallons)                         as total_gallons
    from &loads_lib..loads l
    inner join ns.fuel_summary f
      on l.truck_id = f.truck_id
      and datepart(l.load_dttm) = f.fill_date
    where datepart(l.load_dttm) >= &cutoff_dt.
    group by l.driver_id;
  quit;

  /* ── Step 4: Margin contribution by driver ── */
  proc sql;
    create table work.drv_margin as
    select
      l.driver_id,
      sum(m.gross_margin_usd)                as total_margin,
      count(distinct l.job_id)               as jobs_worked,
      calculated total_margin / 
        max(count(*), 1)                     as margin_per_load
    from &loads_lib..loads l
    inner join &margin_lib..job_margin m
      on l.job_id = m.job_id
    where datepart(l.load_dttm) >= &cutoff_dt.
    group by l.driver_id;
  quit;

  /* ── Step 5: Combine and calculate composite score ── */
  proc sql;
    create table work.drv_combined as
    select
      a.driver_id,
      a.shift_days,
      a.total_loads,
      a.total_tons,
      a.loads_per_day,
      a.tons_per_day,
      b.total_miles,
      b.idle_pct,
      coalesce(c.total_gallons, 0)           as total_gallons,
      case when coalesce(c.total_gallons,0) > 0
        then b.total_miles / c.total_gallons
        else .
      end                                    as mpg,
      coalesce(d.total_margin, 0)            as total_margin,
      coalesce(d.margin_per_load, 0)         as margin_per_load,
      coalesce(d.jobs_worked, 0)             as jobs_worked
    from work.drv_loads a
    left join work.drv_trips  b on a.driver_id = b.driver_id
    left join work.drv_fuel   c on a.driver_id = c.driver_id
    left join work.drv_margin d on a.driver_id = d.driver_id;
  quit;

  /* ── Step 6: Score each driver vs. fleet averages ── */
  proc sql noprint;
    select avg(loads_per_day), avg(mpg), avg(idle_pct), avg(margin_per_load)
    into :fleet_lpd, :fleet_mpg, :fleet_idle, :fleet_mpl
    from work.drv_combined;
  quit;

  data &out_lib..&out_table.;
    set work.drv_combined;

    /* Loads per day score: 25 pts, linear scale vs. fleet avg */
    if &fleet_lpd. > 0 then
      score_loads = min(25, (loads_per_day / &fleet_lpd.) * 25);
    else score_loads = 12.5;  /* neutral if no baseline */

    /* Fuel efficiency score: 25 pts */
    if &fleet_mpg. > 0 and not missing(mpg) then
      score_fuel = min(25, (mpg / &fleet_mpg.) * 25);
    else score_fuel = 12.5;

    /* Idle time score: 20 pts — lower idle = higher score */
    if not missing(idle_pct) then
      score_idle = max(0, 20 - (idle_pct / 5));  /* lose 1 pt per 5% idle above 0 */
    else score_idle = 10;

    /* Margin contribution score: 30 pts */
    if &fleet_mpl. > 0 then
      score_margin = min(30, (margin_per_load / &fleet_mpl.) * 30);
    else score_margin = 15;

    composite_score = score_loads + score_fuel + score_idle + score_margin;

    /* Grade */
    length grade $2;
    select;
      when (composite_score >= 90) grade = 'A+';
      when (composite_score >= 80) grade = 'A';
      when (composite_score >= 70) grade = 'B';
      when (composite_score >= 60) grade = 'C';
      otherwise                    grade = 'D';
    end;

    scored_dt    = today();
    lookback_days = &lookback_days.;
    format scored_dt date9.;
    
    label
      driver_id       = 'Driver ID'
      composite_score = 'Composite Score (0-100)'
      grade           = 'Grade'
      loads_per_day   = 'Avg Loads Per Shift Day'
      tons_per_day    = 'Avg Tons Per Shift Day'
      mpg             = 'Fuel Efficiency (MPG)'
      idle_pct        = 'Idle Time %'
      margin_per_load = 'Gross Margin Per Load ($)'
      total_margin    = 'Total Gross Margin ($)'
      jobs_worked     = 'Distinct Jobs';
  run;

  %put NOTE: [ns_driver_scorecard] Scorecard written to &out_lib..&out_table.;

  proc print data=&out_lib..&out_table. noobs label;
    title "North Star Hauling — Driver Scorecard (Last &lookback_days. Days)";
    var driver_id composite_score grade loads_per_day mpg idle_pct margin_per_load;
    format composite_score 6.1 mpg 6.1 idle_pct 6.1 margin_per_load dollar10.2;
  run;

%mend ns_driver_scorecard;
