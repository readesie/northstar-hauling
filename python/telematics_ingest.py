"""
telematics_ingest.py
North Star Hauling Co. — Telematics API Ingest

Purpose  : Pulls daily trip summary data from telematics provider API
           (Samsara-compatible endpoint) and loads into SQL Server staging
           table stg_telematics. Designed to run via Windows Task Scheduler
           at 05:15 AM daily before the SAS ETL kicks off at 05:30.

Provider : Samsara or Motive (both expose similar REST APIs; toggle via
           TELEMATICS_PROVIDER env var)

Usage    : python telematics_ingest.py [--date YYYY-MM-DD]
           If --date not supplied, defaults to yesterday.
           
Dependencies:
    pip install requests pyodbc python-dotenv

Environment variables (stored in .env or Windows environment):
    TELEMATICS_API_KEY     - API token
    TELEMATICS_BASE_URL    - Base URL for provider API
    TELEMATICS_PROVIDER    - 'samsara' or 'motive'
    SQL_SERVER             - SQL Server host (e.g. NS-SERVER-01)
    SQL_DATABASE           - Database name (e.g. ns_hauling)
    SQL_DRIVER             - ODBC driver string
"""

import os
import sys
import argparse
import logging
import json
from datetime import datetime, timedelta, timezone
from typing import Optional

import requests
import pyodbc
from dotenv import load_dotenv

# ─── CONFIGURATION ────────────────────────────────────────────────────────────

load_dotenv()

LOG_DIR = r"C:\NorthStar\Logs"
os.makedirs(LOG_DIR, exist_ok=True)

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    handlers=[
        logging.FileHandler(
            os.path.join(LOG_DIR, f"telematics_ingest_{datetime.now():%Y%m%d}.log")
        ),
        logging.StreamHandler(sys.stdout),
    ],
)
log = logging.getLogger("ns.telematics")

# ─── SQL SERVER CONNECTION ─────────────────────────────────────────────────────

def get_sql_connection() -> pyodbc.Connection:
    """Return a pyodbc connection to the NS SQL Server instance."""
    conn_str = (
        f"DRIVER={{{os.getenv('SQL_DRIVER', 'ODBC Driver 17 for SQL Server')}}};"
        f"SERVER={os.getenv('SQL_SERVER', 'NS-SERVER-01')};"
        f"DATABASE={os.getenv('SQL_DATABASE', 'ns_hauling')};"
        "Trusted_Connection=yes;"  # Windows Auth — no credentials in code
    )
    return pyodbc.connect(conn_str)


# ─── API CLIENTS ──────────────────────────────────────────────────────────────

def fetch_samsara_trips(api_key: str, base_url: str, trip_date: str) -> list[dict]:
    """
    Pull trip summaries from Samsara API for a given date.
    Returns list of normalized trip records.
    """
    headers = {"Authorization": f"Bearer {api_key}"}
    start_dt = f"{trip_date}T00:00:00Z"
    end_dt   = f"{trip_date}T23:59:59Z"

    url = f"{base_url}/fleet/trips"
    params = {
        "startTime": start_dt,
        "endTime":   end_dt,
    }

    log.info(f"Fetching Samsara trips for {trip_date}")
    resp = requests.get(url, headers=headers, params=params, timeout=30)
    resp.raise_for_status()
    data = resp.json()

    trips = []
    for vehicle in data.get("data", []):
        truck_id = vehicle.get("vehicle", {}).get("externalIds", {}).get("ns_truck_id", "")
        for trip in vehicle.get("trips", []):
            trips.append({
                "truck_id":       truck_id,
                "trip_date":      trip_date,
                "miles_driven":   round(trip.get("distanceMiles", 0.0), 2),
                "idle_minutes":   round(trip.get("idlingDurationMs", 0) / 60000, 1),
                "engine_hours":   round(trip.get("drivingDurationMs", 0) / 3600000, 2),
                "max_speed_mph":  round(trip.get("maxSpeedMilesPerHour", 0.0), 1),
                "start_address":  trip.get("startAddress", {}).get("formattedAddress", ""),
                "end_address":    trip.get("endAddress",   {}).get("formattedAddress", ""),
                "provider":       "samsara",
                "raw_json":       json.dumps(trip),
            })
    return trips


def fetch_motive_trips(api_key: str, base_url: str, trip_date: str) -> list[dict]:
    """
    Pull trip summaries from Motive (KeepTruckin) API.
    Normalized to same schema as Samsara output.
    """
    headers = {
        "X-Api-Key":    api_key,
        "Content-Type": "application/json",
    }
    url = f"{base_url}/v1/hos_logs"
    params = {"start_date": trip_date, "end_date": trip_date, "per_page": 100}

    log.info(f"Fetching Motive trips for {trip_date}")
    resp = requests.get(url, headers=headers, params=params, timeout=30)
    resp.raise_for_status()
    data = resp.json()

    trips = []
    for log_entry in data.get("hos_logs", []):
        trips.append({
            "truck_id":       log_entry.get("vehicle", {}).get("number", ""),
            "trip_date":      trip_date,
            "miles_driven":   round(log_entry.get("distance", 0.0), 2),
            "idle_minutes":   0.0,   # Motive doesn't expose idle in HOS logs
            "engine_hours":   round(log_entry.get("drive_time", 0) / 3600, 2),
            "max_speed_mph":  0.0,
            "start_address":  "",
            "end_address":    "",
            "provider":       "motive",
            "raw_json":       json.dumps(log_entry),
        })
    return trips


# ─── STAGING LOAD ─────────────────────────────────────────────────────────────

UPSERT_SQL = """
MERGE dbo.stg_telematics AS target
USING (VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, GETDATE()))
  AS source (truck_id, trip_date, miles_driven, idle_minutes,
             engine_hours, max_speed_mph, start_address, end_address,
             provider, ingested_dt)
ON target.truck_id = source.truck_id AND target.trip_date = source.trip_date
WHEN MATCHED THEN
  UPDATE SET
    miles_driven   = source.miles_driven,
    idle_minutes   = source.idle_minutes,
    engine_hours   = source.engine_hours,
    max_speed_mph  = source.max_speed_mph,
    ingested_dt    = source.ingested_dt
WHEN NOT MATCHED THEN
  INSERT (truck_id, trip_date, miles_driven, idle_minutes, engine_hours,
          max_speed_mph, start_address, end_address, provider, ingested_dt)
  VALUES (source.truck_id, source.trip_date, source.miles_driven,
          source.idle_minutes, source.engine_hours, source.max_speed_mph,
          source.start_address, source.end_address, source.provider,
          source.ingested_dt);
"""


def load_to_staging(conn: pyodbc.Connection, trips: list[dict]) -> int:
    """Upsert trip records into stg_telematics. Returns rows merged."""
    if not trips:
        log.warning("No trips to load.")
        return 0

    cursor = conn.cursor()
    rows = [
        (
            t["truck_id"], t["trip_date"], t["miles_driven"],
            t["idle_minutes"], t["engine_hours"], t["max_speed_mph"],
            t["start_address"], t["end_address"], t["provider"],
        )
        for t in trips
    ]
    cursor.executemany(UPSERT_SQL, rows)
    conn.commit()
    log.info(f"Merged {len(rows)} trip record(s) into stg_telematics.")
    return len(rows)


# ─── MAIN ─────────────────────────────────────────────────────────────────────

def main(trip_date: Optional[str] = None) -> None:
    if trip_date is None:
        trip_date = (datetime.now() - timedelta(days=1)).strftime("%Y-%m-%d")

    log.info(f"=== North Star Hauling — Telematics Ingest | {trip_date} ===")

    api_key   = os.environ["TELEMATICS_API_KEY"]
    base_url  = os.environ["TELEMATICS_BASE_URL"]
    provider  = os.getenv("TELEMATICS_PROVIDER", "samsara").lower()

    if provider == "samsara":
        trips = fetch_samsara_trips(api_key, base_url, trip_date)
    elif provider == "motive":
        trips = fetch_motive_trips(api_key, base_url, trip_date)
    else:
        raise ValueError(f"Unknown provider: {provider}. Use 'samsara' or 'motive'.")

    log.info(f"Retrieved {len(trips)} trip record(s) from {provider}.")

    with get_sql_connection() as conn:
        loaded = load_to_staging(conn, trips)

    log.info(f"=== Telematics ingest complete — {loaded} record(s) staged ===")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="North Star Hauling — Telematics Ingest")
    parser.add_argument("--date", type=str, default=None,
                        help="Trip date in YYYY-MM-DD format (default: yesterday)")
    args = parser.parse_args()
    main(trip_date=args.date)
