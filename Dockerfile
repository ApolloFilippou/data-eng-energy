FROM python:3.12-slim

COPY requirements.txt .
RUN pip install -r requirements.txt
RUN pip install dbt-duckdb
RUN pip install dagster-webserver
RUN mkdir -p /opt/dagster/dagster_home