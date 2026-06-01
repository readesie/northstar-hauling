"""
fuel_api_pull.py
North Star Hauling Co. — Fuel Card Transaction Ingest

Purpose  : Pulls fuel card transactions from WEX or Comdata API and loads
           into SQL Server staging table stg_fuel_txn. Runs via Task
           Scheduler at 05:00 AM daily, ahead of the SAS ETL chain.

Usage    : python fuel_api_pull.py [--date YYYY-MM-DD]
           Defaults to yesterday if --date not supplied.

Dependencies:
    pip install requests pyodbc python-dotenv

Environment variables:
    FUEL_CARD_PROVIDER    - 'wex' or 'comdata'
    FUEL_CARD_API_KEY     - API credential
    FUEL_CARD_API_SECRET  - API secret (WEX OAuth)
    FUEL_CARD_BASE_URL    - Base URL
    SQL_SERVER, SQL_DATABASE, SQL_DRIVER  - same as telematics_ingest.py
"""

import os
import sys
import argparse
import logging
from datetime import datetime, timedelta
from typing import Optional

import requests
import pyodbc
from dotenv import load_dotenv

load_dotenv()

LOG_DIR = r"C:\NorthStar\Logs"
os.makedirs(LOG_DIR, exist_ok=True)

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    handlers=[
        logging.FileHandler(
            os.path.join(LOG_DIR, f"fuel_ingest_{datetime.now():%Y%m%d}.log")
        ),
        logging.StreamHandler(sys.stdout),
    ],
)
log = logging.getLogger("ns.fuel")


def get_sql_connection() -> pyodbc.Connection:
    conn_str = (
        f"DRIVER={{{os.getenv('SQL_DRIVER', 'ODBC Driver 17 for SQL Server')}}};"
        f"SERVER={os.getenv('SQL_SERVER', 'NS-SERVER-01')};"
        f"DATABASE={os.getenv('SQL_DATABASE', 'ns_hauling')};"
        "Trusted_Connection=yes;"
    )
    return pyodbc.connect(conn_str)


def fetch_wex_transactions(api_key: str, api_secret: str, base_url: str, txn_date: str) -> list[dict]:
    """Pull WEX fuel transactions for a given date."""
    # OAuth token request
    token_resp = requests.post(
        f"{base_url}/auth/token",
        data={"grant_type": "client_credentials",
              "client_id": api_key, "client_secret": api_secret},
        timeout=20
    )
    token_resp.raise_for_status()
    token = token_resp.json()["access_token"]

    headers = {"Authorization": f"Bearer {token}"}
    resp = requests.get(
        f"{base_url}/transactions",
        headers=headers,
        params={"transactionDate": txn_date},
        timeout=30
    )
    resp.raise_for_status()

    txns = []
    for t in resp.json().get("transactions", []):
        txns.append({
            "truck_id":          t.get("vehicleId", ""),
            "fill_date":         txn_date,
            "fill_datetime":     t.get("transactionDateTime", ""),
            "gallons":           float(t.get("quantity", 0)),
            "price_per_gallon":  float(t.get("unitPrice", 0)),
            "total_cost":        float(t.get("transactionAmount", 0)),
            "odometer":          t.get("odometer"),
            "station_name":      t.get("merchantName", ""),
            "station_city":      t.get("merchantCity", ""),
            "station_state":     t.get("merchantState", ""),
            "fuel_type":         t.get("productDescription", "DIESEL"),
            "provider":          "wex",
        })
    return txns


def fetch_comdata_transactions(api_key: str, base_url: str, txn_date: str) -> list[dict]:
    """Pull Comdata fuel transactions for a given date."""
    headers = {"apiKey": api_key, "Content-Type": "application/json"}
    resp = requests.get(
        f"{base_url}/v2/transactions",
        headers=headers,
        params={"startDate": txn_date, "endDate": txn_date},
        timeout=30
    )
    resp.raise_for_status()

    txns = []
    for t in resp.json().get("data", []):
        txns.append({
            "truck_id":          t.get("unitNumber", ""),
            "fill_date":         txn_date,
            "fill_datetime":     t.get("transactionTime", ""),
            "gallons":           float(t.get("quantity", 0)),
            "price_per_gallon":  float(t.get("retailPPU", 0)),
            "total_cost":        float(t.get("discountedAmount", 0)),
            "odometer":          t.get("odometer"),
            "station_name":      t.get("locationName", ""),
            "station_city":      t.get("locationCity", ""),
            "station_state":     t.get("locationState", ""),
            "fuel_type":         "DIESEL",
            "provider":          "comdata",
        })
    return txns


UPSERT_SQL = """
MERGE dbo.stg_fuel_txn AS target
USING (VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, GETDATE()))
  AS source (truck_id, fill_date, fill_datetime, gallons, price_per_gallon,
             total_cost, odometer, station_name, station_city, station_state,
             fuel_type, ingested_dt)
ON  target.truck_id  = source.truck_id
AND target.fill_datetime = source.fill_datetime
WHEN MATCHED THEN
  UPDATE SET
    gallons           = source.gallons,
    price_per_gallon  = source.price_per_gallon,
    total_cost        = source.total_cost,
    ingested_dt       = source.ingested_dt
WHEN NOT MATCHED THEN
  INSERT (truck_id, fill_date, fill_datetime, gallons, price_per_gallon,
          total_cost, odometer, station_name, station_city, station_state,
          fuel_type, ingested_dt)
  VALUES (source.truck_id, source.fill_date, source.fill_datetime,
          source.gallons, source.price_per_gallon, source.total_cost,
          source.odometer, source.station_name, source.station_city,
          source.station_state, source.fuel_type, source.ingested_dt);
"""


def load_to_staging(conn: pyodbc.Connection, txns: list[dict]) -> int:
    if not txns:
        log.warning("No fuel transactions to load.")
        return 0
    cursor = conn.cursor()
    rows = [
        (t["truck_id"], t["fill_date"], t["fill_datetime"], t["gallons"],
         t["price_per_gallon"], t["total_cost"], t["odometer"],
         t["station_name"], t["station_city"], t["station_state"], t["fuel_type"])
        for t in txns
    ]
    cursor.executemany(UPSERT_SQL, rows)
    conn.commit()
    log.info(f"Merged {len(rows)} fuel transaction(s) into stg_fuel_txn.")
    return len(rows)


def main(txn_date: Optional[str] = None) -> None:
    if txn_date is None:
        txn_date = (datetime.now() - timedelta(days=1)).strftime("%Y-%m-%d")

    log.info(f"=== North Star Hauling — Fuel Card Ingest | {txn_date} ===")

    provider  = os.getenv("FUEL_CARD_PROVIDER", "wex").lower()
    api_key   = os.environ["FUEL_CARD_API_KEY"]
    base_url  = os.environ["FUEL_CARD_BASE_URL"]

    if provider == "wex":
        api_secret = os.environ["FUEL_CARD_API_SECRET"]
        txns = fetch_wex_transactions(api_key, api_secret, base_url, txn_date)
    elif provider == "comdata":
        txns = fetch_comdata_transactions(api_key, base_url, txn_date)
    else:
        raise ValueError(f"Unknown fuel card provider: {provider}")

    log.info(f"Retrieved {len(txns)} transaction(s) from {provider}.")

    with get_sql_connection() as conn:
        loaded = load_to_staging(conn, txns)

    log.info(f"=== Fuel ingest complete — {loaded} record(s) staged ===")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="North Star Hauling — Fuel Card Ingest")
    parser.add_argument("--date", type=str, default=None,
                        help="Transaction date YYYY-MM-DD (default: yesterday)")
    args = parser.parse_args()
    main(txn_date=args.date)
