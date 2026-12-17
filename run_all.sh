#!/usr/bin/env bash
# Builds the database and runs every script in order.
# Usage:  ./run_all.sh  [mysql options, e.g. -u root -p]
set -e
cd "$(dirname "$0")"
for f in sql/01_schema.sql sql/02_load_data.sql sql/03_data_cleaning.sql \
         sql/04_business_analysis.sql sql/05_customer_analytics.sql \
         sql/06_views_procedures_triggers.sql sql/07_query_optimization.sql; do
  echo "==> $f"
  mysql --local-infile=1 -t "$@" < "$f"
done
