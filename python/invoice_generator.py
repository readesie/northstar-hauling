"""
invoice_generator.py
North Star Hauling Co. — PDF Invoice Generation

Purpose  : Queries completed jobs from SQL Server, generates professional
           PDF invoices using ReportLab, saves to the invoices share, and
           updates invoice status in the database.

Usage    : python invoice_generator.py [--job_id JOB_ID]
           If --job_id not supplied, generates invoices for all uninvoiced
           completed jobs.

Dependencies:
    pip install reportlab pyodbc python-dotenv
"""

import os
import argparse
import logging
from datetime import datetime
from typing import Optional

import pyodbc
from reportlab.lib.pagesizes import letter
from reportlab.lib.styles import getSampleStyleSheet, ParagraphStyle
from reportlab.lib.units import inch
from reportlab.lib import colors
from reportlab.platypus import (
    SimpleDocTemplate, Paragraph, Spacer, Table, TableStyle, HRFlowable
)
from dotenv import load_dotenv

load_dotenv()

LOG_DIR     = r"C:\NorthStar\Logs"
INVOICE_DIR = r"\\NS-SERVER-01\invoices"
os.makedirs(LOG_DIR, exist_ok=True)
os.makedirs(INVOICE_DIR, exist_ok=True)

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
    handlers=[
        logging.FileHandler(os.path.join(LOG_DIR, f"invoicing_{datetime.now():%Y%m%d}.log")),
        logging.StreamHandler(),
    ],
)
log = logging.getLogger("ns.invoicing")

# ─── BRAND COLORS ─────────────────────────────────────────────────────────────
NS_NAVY   = colors.HexColor("#1B2A4A")
NS_GOLD   = colors.HexColor("#C8922A")
NS_LIGHT  = colors.HexColor("#F5F5F0")
NS_GRAY   = colors.HexColor("#6B7280")


def get_sql_connection() -> pyodbc.Connection:
    conn_str = (
        f"DRIVER={{{os.getenv('SQL_DRIVER', 'ODBC Driver 17 for SQL Server')}}};"
        f"SERVER={os.getenv('SQL_SERVER', 'NS-SERVER-01')};"
        f"DATABASE={os.getenv('SQL_DATABASE', 'ns_hauling')};"
        "Trusted_Connection=yes;"
    )
    return pyodbc.connect(conn_str)


def fetch_uninvoiced_jobs(conn: pyodbc.Connection, job_id: Optional[str] = None) -> list[dict]:
    """Return completed, uninvoiced jobs with load detail."""
    where = "AND j.job_id = ?" if job_id else ""
    params = (job_id,) if job_id else ()

    sql = f"""
    SELECT
        j.job_id,
        j.job_number,
        c.customer_name,
        c.billing_address,
        c.billing_city,
        c.billing_state,
        c.billing_zip,
        c.primary_contact,
        c.payment_terms,
        j.job_type,
        j.material_type,
        j.pickup_location,
        j.delivery_location,
        j.start_date,
        j.end_date,
        j.contracted_rate,
        j.contracted_unit,
        SUM(l.tons)     AS total_tons,
        COUNT(l.load_id) AS total_loads,
        SUM(l.tons) * j.contracted_rate AS invoice_amount
    FROM dbo.jobs j
    INNER JOIN dbo.customers c  ON j.customer_id = c.customer_id
    INNER JOIN dbo.loads l      ON j.job_id = l.job_id
    WHERE j.status = 'COMPLETE'
      AND j.invoiced = 0
      {where}
    GROUP BY
        j.job_id, j.job_number, c.customer_name, c.billing_address,
        c.billing_city, c.billing_state, c.billing_zip, c.primary_contact,
        c.payment_terms, j.job_type, j.material_type, j.pickup_location,
        j.delivery_location, j.start_date, j.end_date,
        j.contracted_rate, j.contracted_unit
    ORDER BY j.end_date
    """
    cursor = conn.cursor()
    cursor.execute(sql, params)
    cols = [c[0] for c in cursor.description]
    return [dict(zip(cols, row)) for row in cursor.fetchall()]


def generate_invoice_pdf(job: dict, invoice_number: str) -> str:
    """Build a PDF invoice for a job record. Returns output file path."""
    invoice_date = datetime.now().strftime("%B %d, %Y")
    due_date_str = f"Net {job['payment_terms']} days from invoice date"

    filename = f"NSH-INV-{invoice_number}_{job['job_number']}.pdf"
    filepath = os.path.join(INVOICE_DIR, filename)

    doc = SimpleDocTemplate(
        filepath,
        pagesize=letter,
        leftMargin=0.75*inch,
        rightMargin=0.75*inch,
        topMargin=0.75*inch,
        bottomMargin=0.75*inch,
    )

    styles = getSampleStyleSheet()
    elements = []

    # ── Header ──
    header_data = [[
        Paragraph(
            '<font size="20" color="#1B2A4A"><b>⭐ NORTH STAR HAULING CO.</b></font><br/>'
            '<font size="9" color="#6B7280">Minneapolis–Saint Paul Metro · Licensed & Insured<br/>'
            'DOT# 000000 · ns-hauling.com</font>',
            styles["Normal"]
        ),
        Paragraph(
            f'<font size="22" color="#C8922A"><b>INVOICE</b></font><br/>'
            f'<font size="9" color="#6B7280">'
            f'Invoice #: <b>{invoice_number}</b><br/>'
            f'Date: {invoice_date}<br/>'
            f'Job #: {job["job_number"]}</font>',
            ParagraphStyle("right", parent=styles["Normal"], alignment=2)
        )
    ]]
    header_table = Table(header_data, colWidths=[4*inch, 3*inch])
    header_table.setStyle(TableStyle([
        ("VALIGN", (0,0), (-1,-1), "TOP"),
        ("BOTTOMPADDING", (0,0), (-1,-1), 12),
    ]))
    elements.append(header_table)
    elements.append(HRFlowable(width="100%", thickness=2, color=NS_NAVY))
    elements.append(Spacer(1, 0.2*inch))

    # ── Bill To / Job Summary ──
    bill_to = (
        f"<b>BILL TO</b><br/>"
        f"{job['customer_name']}<br/>"
        f"Attn: {job['primary_contact']}<br/>"
        f"{job['billing_address']}<br/>"
        f"{job['billing_city']}, {job['billing_state']} {job['billing_zip']}"
    )
    job_summary = (
        f"<b>JOB DETAILS</b><br/>"
        f"Type: {job['job_type']}<br/>"
        f"Material: {job['material_type']}<br/>"
        f"Pickup: {job['pickup_location']}<br/>"
        f"Delivery: {job['delivery_location']}<br/>"
        f"Dates: {job['start_date']} – {job['end_date']}"
    )
    addr_data = [[
        Paragraph(bill_to, styles["Normal"]),
        Paragraph(job_summary, styles["Normal"])
    ]]
    addr_table = Table(addr_data, colWidths=[3.5*inch, 3.5*inch])
    addr_table.setStyle(TableStyle([
        ("BACKGROUND", (0,0), (0,0), NS_LIGHT),
        ("BACKGROUND", (1,0), (1,0), NS_LIGHT),
        ("BOX", (0,0), (0,0), 0.5, NS_GRAY),
        ("BOX", (1,0), (1,0), 0.5, NS_GRAY),
        ("PADDING", (0,0), (-1,-1), 8),
        ("VALIGN", (0,0), (-1,-1), "TOP"),
    ]))
    elements.append(addr_table)
    elements.append(Spacer(1, 0.25*inch))

    # ── Line Items ──
    line_items = [
        ["Description", "Unit", "Quantity", "Rate", "Amount"],
        [
            f"{job['material_type']} — {job['job_type']}\n"
            f"{job['total_loads']} loads",
            job['contracted_unit'].title(),
            f"{job['total_tons']:.2f}",
            f"${job['contracted_rate']:.2f}",
            f"${job['invoice_amount']:,.2f}",
        ]
    ]

    li_table = Table(
        line_items,
        colWidths=[3.0*inch, 0.8*inch, 0.9*inch, 0.9*inch, 1.0*inch]
    )
    li_table.setStyle(TableStyle([
        ("BACKGROUND",    (0,0), (-1,0), NS_NAVY),
        ("TEXTCOLOR",     (0,0), (-1,0), colors.white),
        ("FONTNAME",      (0,0), (-1,0), "Helvetica-Bold"),
        ("FONTSIZE",      (0,0), (-1,0), 9),
        ("ALIGN",         (2,0), (-1,-1), "RIGHT"),
        ("GRID",          (0,0), (-1,-1), 0.5, colors.lightgrey),
        ("ROWBACKGROUNDS",(0,1), (-1,-1), [colors.white, NS_LIGHT]),
        ("PADDING",       (0,0), (-1,-1), 6),
        ("FONTSIZE",      (0,1), (-1,-1), 9),
    ]))
    elements.append(li_table)
    elements.append(Spacer(1, 0.15*inch))

    # ── Totals ──
    totals_data = [
        ["", "", "", "Subtotal:", f"${job['invoice_amount']:,.2f}"],
        ["", "", "", "Tax (0%):", "$0.00"],
        ["", "", "", "TOTAL DUE:", f"${job['invoice_amount']:,.2f}"],
    ]
    totals_table = Table(
        totals_data,
        colWidths=[3.0*inch, 0.8*inch, 0.9*inch, 0.9*inch, 1.0*inch]
    )
    totals_table.setStyle(TableStyle([
        ("ALIGN",      (3,0), (-1,-1), "RIGHT"),
        ("FONTNAME",   (3,2), (-1,2), "Helvetica-Bold"),
        ("FONTSIZE",   (0,0), (-1,-1), 9),
        ("LINEABOVE",  (3,2), (-1,2), 1.5, NS_NAVY),
        ("TEXTCOLOR",  (3,2), (-1,2), NS_NAVY),
        ("FONTSIZE",   (3,2), (-1,2), 11),
    ]))
    elements.append(totals_table)
    elements.append(Spacer(1, 0.3*inch))
    elements.append(HRFlowable(width="100%", thickness=1, color=NS_GRAY))

    # ── Footer ──
    elements.append(Spacer(1, 0.1*inch))
    elements.append(Paragraph(
        f'<font size="9" color="#6B7280">'
        f'Payment terms: {due_date_str}. '
        f'Make checks payable to <b>North Star Hauling Co.</b> — '
        f'ACH and credit card accepted. Questions? contact@ns-hauling.com</font>',
        styles["Normal"]
    ))

    doc.build(elements)
    log.info(f"Generated invoice: {filepath}")
    return filepath


def mark_invoiced(conn: pyodbc.Connection, job_id: str, invoice_number: str) -> None:
    cursor = conn.cursor()
    cursor.execute(
        "UPDATE dbo.jobs SET invoiced=1, invoice_number=?, invoice_date=GETDATE() "
        "WHERE job_id=?",
        (invoice_number, job_id)
    )
    conn.commit()


def next_invoice_number(conn: pyodbc.Connection) -> str:
    cursor = conn.cursor()
    cursor.execute(
        "SELECT ISNULL(MAX(CAST(REPLACE(invoice_number,'NSH-','') AS INT)),1000)+1 "
        "FROM dbo.jobs WHERE invoice_number IS NOT NULL"
    )
    seq = cursor.fetchone()[0]
    return f"NSH-{seq:05d}"


def main(job_id: Optional[str] = None) -> None:
    log.info("=== North Star Hauling — Invoice Generator ===")
    with get_sql_connection() as conn:
        jobs = fetch_uninvoiced_jobs(conn, job_id)
        log.info(f"Found {len(jobs)} uninvoiced job(s).")
        for job in jobs:
            inv_num = next_invoice_number(conn)
            generate_invoice_pdf(job, inv_num)
            mark_invoiced(conn, job["job_id"], inv_num)
    log.info(f"=== Invoice generation complete — {len(jobs)} invoice(s) produced ===")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="North Star Hauling — Invoice Generator")
    parser.add_argument("--job_id", type=str, default=None,
                        help="Generate invoice for a specific job_id only")
    args = parser.parse_args()
    main(job_id=args.job_id)
