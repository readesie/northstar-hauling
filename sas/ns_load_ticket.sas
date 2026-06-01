/*=============================================================================
  NS_LOAD_TICKET.SAS — Macro: %ns_load_ticket
  North Star Hauling Co.
  
  Purpose : Reads daily load ticket CSV drops from the incoming folder,
            validates required fields, appends to the permanent loads table,
            and moves processed files to the archive directory.
            
  Parameters:
    input_path  - Directory containing incoming load ticket CSVs
    out_lib     - SAS library for output (permanent loads table)
    out_table   - Output table name (default: loads)
    arch_lib    - Archive library for processed source files
    
  Output  : &out_lib..&out_table. (append)
            Validation report printed to log
            
  Notes   : CSV format must match load_tickets_sample.csv schema.
            Duplicate load_id values are rejected with log warning.
=============================================================================*/

%macro ns_load_ticket(
  input_path = ,
  out_lib    = ns,
  out_table  = loads,
  arch_lib   = nsarch
);

  %put NOTE: [ns_load_ticket] Begin — &sysdatetime.;
  %put NOTE: [ns_load_ticket] Input path: &input_path.;

  /* ── Read all CSVs in the incoming directory ── */
  filename indir "&input_path." pipe 
    "dir /b ""&input_path.*.csv""" lrecl=256;

  data _null_;
    infile indir truncover;
    input fname $256.;
    fname = strip(fname);
    if fname ne '' then
      call symputx(cats('file', put(_n_, 3. -l)), fname);
    call symputx('file_count', _n_);
  run;

  %if &file_count. = 0 %then %do;
    %put WARNING: [ns_load_ticket] No CSV files found in &input_path.. Skipping.;
    %return;
  %end;

  %put NOTE: [ns_load_ticket] Found &file_count. file(s) to process.;

  /* ── Process each file ── */
  %do i = 1 %to &file_count.;
    %let current_file = &&file&i.;
    %put NOTE: [ns_load_ticket] Processing: &current_file.;

    data work.ns_raw_load;
      infile "&input_path.&current_file."
        dsd dlm=',' missover firstobs=2 lrecl=1024;
      length
        load_id       $ 20
        truck_id      $ 10
        driver_id     $ 15
        job_id        $ 20
        material_type $ 30
        pickup_loc    $ 60
        delivery_loc  $ 60
        load_dttm     $ 20
        tons           8
        load_number    8
        notes         $ 200
        source_file   $ 256;
      input
        load_id       $
        truck_id      $
        driver_id     $
        job_id        $
        material_type $
        pickup_loc    $
        delivery_loc  $
        load_dttm     $
        tons
        load_number
        notes         $;
      source_file = "&current_file.";
      ingested_dt  = today();
      format ingested_dt date9.;
    run;

    /* ── Validation ── */
    data work.ns_valid_load work.ns_invalid_load;
      set work.ns_raw_load;
      length reject_reason $ 200;
      reject_reason = '';
      if missing(load_id)       then reject_reason = trim(reject_reason) || 'Missing load_id; ';
      if missing(truck_id)      then reject_reason = trim(reject_reason) || 'Missing truck_id; ';
      if missing(job_id)        then reject_reason = trim(reject_reason) || 'Missing job_id; ';
      if missing(tons) or tons le 0  
                                then reject_reason = trim(reject_reason) || 'Invalid tons; ';
      if missing(load_dttm)     then reject_reason = trim(reject_reason) || 'Missing load_dttm; ';
      if reject_reason = '' then output work.ns_valid_load;
      else output work.ns_invalid_load;
    run;

    /* ── Log invalid records ── */
    %let n_invalid = 0;
    proc sql noprint;
      select count(*) into :n_invalid from work.ns_invalid_load;
    quit;
    %if &n_invalid. > 0 %then %do;
      %put WARNING: [ns_load_ticket] &n_invalid. invalid record(s) in &current_file. — see work.ns_invalid_load;
      proc print data=work.ns_invalid_load noobs;
        title "INVALID LOAD TICKETS — &current_file.";
        var load_id truck_id job_id tons reject_reason;
      run;
    %end;

    /* ── Deduplicate against permanent table ── */
    %if %sysfunc(exist(&out_lib..&out_table.)) %then %do;
      proc sql noprint;
        create table work.ns_new_loads as
          select a.*
          from work.ns_valid_load a
          where a.load_id not in (select load_id from &out_lib..&out_table.);
      quit;
      %let n_dupes = %eval(
        %sysfunc(attrn(%sysfunc(open(work.ns_valid_load)), nobs)) -
        %sysfunc(attrn(%sysfunc(open(work.ns_new_loads)),  nobs))
      );
      %if &n_dupes. > 0 %then
        %put WARNING: [ns_load_ticket] &n_dupes. duplicate load_id(s) suppressed.;
    %end;
    %else %do;
      data work.ns_new_loads;
        set work.ns_valid_load;
      run;
    %end;

    /* ── Append to permanent table ── */
    proc append base=&out_lib..&out_table. data=work.ns_new_loads force; run;

    %let n_appended = %sysfunc(attrn(%sysfunc(open(work.ns_new_loads)), nobs));
    %put NOTE: [ns_load_ticket] Appended &n_appended. record(s) from &current_file.;

  %end; /* end file loop */

  %put NOTE: [ns_load_ticket] Complete — &file_count. file(s) processed.;

%mend ns_load_ticket;
