FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 PIP_NO_CACHE_DIR=1

RUN apt-get update \
    && apt-get install -y --no-install-recommends git \
    && rm -rf /var/lib/apt/lists/*

# Microbatch incremental strategy requires dbt-core >= 1.9
RUN pip install "dbt-core>=1.9" "dbt-postgres>=1.9"

WORKDIR /usr/app/dbt_project
