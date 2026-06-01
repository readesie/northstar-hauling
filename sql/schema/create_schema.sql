-- =============================================================================
-- NORTH STAR HAULING CO. — Full Database Schema
-- SQL Server (Express or Standard)
-- Database: ns_hauling
-- =============================================================================

USE master;
GO

IF NOT EXISTS (SELECT name FROM sys.databases WHERE name = 'ns_hauling')
    CREATE DATABASE ns_hauling;
GO

USE ns_hauling;
GO

-- ─── CUSTOMERS ───────────────────────────────────────────────────────────────

CREATE TABLE dbo.customers (
    customer_id       VARCHAR(20)     NOT NULL,
    customer_name     VARCHAR(100)    NOT NULL,
    customer_type     VARCHAR(30)     NOT NULL  -- GC, HOA, MUNICIPAL, LANDSCAPE, OTHER
        CHECK (customer_type IN ('GC','HOA','MUNICIPAL','LANDSCAPE','OTHER')),
    primary_contact   VARCHAR(80)     NULL,
    contact_phone     VARCHAR(20)     NULL,
    contact_email     VARCHAR(100)    NULL,
    billing_address   VARCHAR(120)    NULL,
    billing_city      VARCHAR(60)     NULL,
    billing_state     CHAR(2)         NULL,
    billing_zip       VARCHAR(10)     NULL,
    payment_terms     SMALLINT        NOT NULL  DEFAULT 30,  -- days
    credit_limit_usd  DECIMAL(10,2)   NULL,
    active            BIT             NOT NULL  DEFAULT 1,
    notes             VARCHAR(500)    NULL,
    created_dt        DATETIME        NOT NULL  DEFAULT GETDATE(),
    updated_dt        DATETIME        NULL,
    CONSTRAINT PK_customers PRIMARY KEY (customer_id)
);
GO

-- ─── TRUCKS (FLEET REGISTRY) ──────────────────────────────────────────────────

CREATE TABLE dbo.trucks (
    truck_id          VARCHAR(10)     NOT NULL,
    truck_number      VARCHAR(10)     NOT NULL,   -- visible number on door
    year              SMALLINT        NOT NULL,
    make              VARCHAR(30)     NOT NULL,
    model             VARCHAR(50)     NOT NULL,
    vin               VARCHAR(17)     NULL,
    license_plate     VARCHAR(15)     NULL,
    dot_number        VARCHAR(20)     NULL,
    truck_type        VARCHAR(30)     NOT NULL    -- TRI_AXLE, TANDEM, SUPER_DUMP, END_DUMP
        CHECK (truck_type IN ('TRI_AXLE','TANDEM','SUPER_DUMP','END_DUMP','OTHER')),
    payload_tons      DECIMAL(5,2)    NULL,
    acquisition_date  DATE            NULL,
    acquisition_cost  DECIMAL(10,2)   NULL,
    odometer_at_acq   INT             NULL,
    current_odometer  INT             NULL,
    status            VARCHAR(20)     NOT NULL    DEFAULT 'ACTIVE'
        CHECK (status IN ('ACTIVE','DOWN','SOLD','RETIRED')),
    telematics_id     VARCHAR(50)     NULL,       -- external ID in telematics system
    notes             VARCHAR(500)    NULL,
    created_dt        DATETIME        NOT NULL    DEFAULT GETDATE(),
    updated_dt        DATETIME        NULL,
    CONSTRAINT PK_trucks PRIMARY KEY (truck_id)
);
GO

-- ─── JOBS (CONTRACT / JOB MASTER) ────────────────────────────────────────────

CREATE TABLE dbo.jobs (
    job_id            VARCHAR(20)     NOT NULL,
    job_number        VARCHAR(20)     NOT NULL,   -- human-readable (e.g. NSH-2024-0042)
    customer_id       VARCHAR(20)     NOT NULL,
    job_type          VARCHAR(30)     NOT NULL    -- AGGREGATE, DEMOLITION, TOPSOIL, GRAVEL, OTHER
        CHECK (job_type IN ('AGGREGATE','DEMOLITION','TOPSOIL','GRAVEL','ROAD_BASE','OTHER')),
    material_type     VARCHAR(50)     NOT NULL,
    pickup_location   VARCHAR(120)    NULL,
    delivery_location VARCHAR(120)    NULL,
    contracted_tons   DECIMAL(10,2)   NULL,
    contracted_rate   DECIMAL(8,4)    NOT NULL,
    contracted_unit   VARCHAR(10)     NOT NULL    DEFAULT 'TON'
        CHECK (contracted_unit IN ('TON','LOAD','HOUR','YARD')),
    estimated_loads   SMALLINT        NULL,
    start_date        DATE            NULL,
    end_date          DATE            NULL,
    actual_end_date   DATE            NULL,
    status            VARCHAR(20)     NOT NULL    DEFAULT 'OPEN'
        CHECK (status IN ('OPEN','IN_PROGRESS','COMPLETE','CANCELLED','ON_HOLD')),
    invoiced          BIT             NOT NULL    DEFAULT 0,
    invoice_number    VARCHAR(20)     NULL,
    invoice_date      DATE            NULL,
    po_number         VARCHAR(50)     NULL,       -- customer PO if required
    notes             VARCHAR(500)    NULL,
    created_dt        DATETIME        NOT NULL    DEFAULT GETDATE(),
    updated_dt        DATETIME        NULL,
    CONSTRAINT PK_jobs        PRIMARY KEY (job_id),
    CONSTRAINT UQ_job_number  UNIQUE (job_number),
    CONSTRAINT FK_jobs_cust   FOREIGN KEY (customer_id) REFERENCES dbo.customers(customer_id)
);
GO

-- ─── LOADS (INDIVIDUAL LOAD TICKETS) ─────────────────────────────────────────

CREATE TABLE dbo.loads (
    load_id           VARCHAR(20)     NOT NULL,
    truck_id          VARCHAR(10)     NOT NULL,
    driver_id         VARCHAR(15)     NULL,
    job_id            VARCHAR(20)     NOT NULL,
    material_type     VARCHAR(50)     NULL,
    pickup_loc        VARCHAR(120)    NULL,
    delivery_loc      VARCHAR(120)    NULL,
    load_dttm         DATETIME        NOT NULL,
    load_number       SMALLINT        NULL,        -- sequence within the day/truck
    tons              DECIMAL(7,3)    NOT NULL,
    ticket_number     VARCHAR(30)     NULL,        -- scale house ticket #
    notes             VARCHAR(200)    NULL,
    source_file       VARCHAR(256)    NULL,
    ingested_dt       DATE            NULL,
    created_dt        DATETIME        NOT NULL    DEFAULT GETDATE(),
    CONSTRAINT PK_loads      PRIMARY KEY (load_id),
    CONSTRAINT FK_loads_job  FOREIGN KEY (job_id)   REFERENCES dbo.jobs(job_id),
    CONSTRAINT FK_loads_truck FOREIGN KEY (truck_id) REFERENCES dbo.trucks(truck_id)
);
GO

-- ─── STAGING: TELEMATICS ─────────────────────────────────────────────────────

CREATE TABLE dbo.stg_telematics (
    stg_id          INT             IDENTITY(1,1)  NOT NULL,
    truck_id        VARCHAR(10)     NOT NULL,
    trip_date       DATE            NOT NULL,
    miles_driven    DECIMAL(8,2)    NULL,
    idle_minutes    DECIMAL(8,1)    NULL,
    engine_hours    DECIMAL(8,2)    NULL,
    max_speed_mph   DECIMAL(5,1)    NULL,
    start_address   VARCHAR(200)    NULL,
    end_address     VARCHAR(200)    NULL,
    provider        VARCHAR(20)     NULL,
    ingested_dt     DATETIME        NULL    DEFAULT GETDATE(),
    CONSTRAINT PK_stg_telematics PRIMARY KEY (stg_id),
    CONSTRAINT UQ_stg_tel UNIQUE (truck_id, trip_date)
);
GO

-- ─── STAGING: FUEL TRANSACTIONS ──────────────────────────────────────────────

CREATE TABLE dbo.stg_fuel_txn (
    stg_id            INT             IDENTITY(1,1)  NOT NULL,
    truck_id          VARCHAR(10)     NOT NULL,
    fill_date         DATE            NOT NULL,
    fill_datetime     VARCHAR(30)     NULL,
    gallons           DECIMAL(7,3)    NULL,
    price_per_gallon  DECIMAL(6,4)    NULL,
    total_cost        DECIMAL(9,2)    NULL,
    odometer          INT             NULL,
    station_name      VARCHAR(100)    NULL,
    station_city      VARCHAR(60)     NULL,
    station_state     CHAR(2)         NULL,
    fuel_type         VARCHAR(20)     NULL    DEFAULT 'DIESEL',
    provider          VARCHAR(20)     NULL,
    ingested_dt       DATETIME        NULL    DEFAULT GETDATE(),
    CONSTRAINT PK_stg_fuel PRIMARY KEY (stg_id)
);
GO

-- ─── INDEXES ─────────────────────────────────────────────────────────────────

CREATE INDEX IX_loads_job_id    ON dbo.loads (job_id);
CREATE INDEX IX_loads_truck_id  ON dbo.loads (truck_id);
CREATE INDEX IX_loads_load_dttm ON dbo.loads (load_dttm);
CREATE INDEX IX_jobs_customer   ON dbo.jobs  (customer_id);
CREATE INDEX IX_jobs_status     ON dbo.jobs  (status, invoiced);
CREATE INDEX IX_stg_tel_date    ON dbo.stg_telematics (trip_date, truck_id);
CREATE INDEX IX_stg_fuel_date   ON dbo.stg_fuel_txn   (fill_date, truck_id);
GO

PRINT 'North Star Hauling schema created successfully.';
GO
