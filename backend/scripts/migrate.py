"""Idempotent SQL migration runner for Supabase PostgreSQL using psycopg."""
from __future__ import annotations

import argparse
import hashlib
import os
import sys
from pathlib import Path

import psycopg
from dotenv import load_dotenv

REPO_ROOT = Path(__file__).resolve().parents[2]
MIGRATIONS_DIR = REPO_ROOT / "supabase" / "migrations"


def sha256_text(content: str) -> str:
    return hashlib.sha256(content.encode("utf-8")).hexdigest()


def ensure_tracking_table(conn: psycopg.Connection) -> None:
    with conn.cursor() as cur:
        cur.execute(
            """
            CREATE TABLE IF NOT EXISTS public.schema_migrations (
                filename TEXT PRIMARY KEY,
                checksum_sha256 TEXT NOT NULL,
                applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
                run_count INTEGER NOT NULL DEFAULT 1
            );
            """
        )
    conn.commit()


def run_migrations(force_reapply: bool = False) -> None:
    load_dotenv(REPO_ROOT / ".env", override=False)
    db_url = os.getenv("DATABASE_URL")
    if not db_url:
        print("ERROR: DATABASE_URL is not set in .env", file=sys.stderr)
        sys.exit(1)

    sql_files = sorted(MIGRATIONS_DIR.glob("*.sql"))
    if not sql_files:
        print(f"No migration files found in {MIGRATIONS_DIR}")
        return

    # prepare_threshold=None disables prepared statements for PgBouncer compatibility
    with psycopg.connect(db_url, autocommit=False, prepare_threshold=None) as conn:
        ensure_tracking_table(conn)
        with conn.cursor() as cur:
            cur.execute("SELECT filename, checksum_sha256 FROM public.schema_migrations")
            applied: dict[str, str] = {row[0]: row[1] for row in cur.fetchall()}

        applied_now = 0
        skipped_now = 0
        for sql_path in sql_files:
            filename = sql_path.name
            sql_text = sql_path.read_text(encoding="utf-8")
            checksum = sha256_text(sql_text)

            already_applied = filename in applied and applied[filename] == checksum
            if already_applied and not force_reapply:
                print(f"[SKIP]  {filename} (already applied, checksum matched)")
                skipped_now += 1
                continue

            action = "RE-APPLY" if filename in applied else "APPLY"
            print(f"[{action}] {filename} ...", flush=True)
            try:
                with conn.cursor() as cur:
                    cur.execute(sql_text)
                    cur.execute(
                        """
                        INSERT INTO public.schema_migrations (filename, checksum_sha256, applied_at, run_count)
                        VALUES (%s, %s, NOW(), 1)
                        ON CONFLICT (filename) DO UPDATE
                        SET checksum_sha256 = EXCLUDED.checksum_sha256,
                            applied_at = NOW(),
                            run_count = public.schema_migrations.run_count + 1
                        """,
                        (filename, checksum),
                    )
                conn.commit()
                applied_now += 1
                print(f"[OK]    {filename}")
            except Exception as exc:
                conn.rollback()
                print(f"[FAIL]  {filename}: {exc}", file=sys.stderr)
                raise

        print(f"\nMigration complete: {applied_now} applied, {skipped_now} skipped (total {len(sql_files)} files).")


def main() -> None:
    parser = argparse.ArgumentParser(description="Run idempotent Supabase SQL migrations.")
    parser.add_argument(
        "--force-reapply",
        action="store_true",
        help="Re-execute all SQL files even if already recorded, proving 100% SQL idempotency.",
    )
    args = parser.parse_args()
    run_migrations(force_reapply=args.force_reapply)


if __name__ == "__main__":
    main()
