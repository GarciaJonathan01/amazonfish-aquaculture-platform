# AmazonFish Aquaculture Platform

## Project Overview

AmazonFish is a Flutter and FastAPI application for managing aquaculture inventory, orders, sales and purchase evidence.

## Academic Context

This project was developed by GR09 at Universidad de las Fuerzas Armadas ESPE. The [original academic repository](https://github.com/JoseProano/amazonfish-aquaculture-platform) documents the shared project. This local portfolio edition starts from the original main branch, including the changes developed on develop.

## Features and Technology Stack

- Flutter mobile interface and FastAPI REST API.
- SQLAlchemy with PostgreSQL, plus SQLite for local tests.
- User and role management, product images, configurable volume discounts, purchase history and private payment evidence.
- Optional Supabase-compatible object storage controlled by the operator.

## Architecture and Security Controls

The mobile application calls the REST API. The API enforces role and ownership rules, stores relational data in the database and uses object storage for attachments. Access JWTs expire after 30 minutes. The API requires a per-environment signing key and accepts an explicit CORS origin list. New password hashes use bcrypt. Account recovery is disabled until a verified recovery channel is available.

## Installation and Configuration

Use Python 3.11 and Flutter 3.38.9. From backend, create a virtual environment and install requirements.txt. Copy .env.example to .env, generate a 32-byte random hex signing key and fill in SECRET_KEY. The sample uses a fresh local SQLite database. For PostgreSQL, set DATABASE_URL to a new local database. The API creates the tables on first startup. The database directory also contains historical SQL for managed installations and optional storage. Those scripts are not needed for a fresh local database without Supabase. Payment evidence and product image storage require a local or separately authorized storage instance.

To create a local administrator explicitly, run python -m provision USER EMAIL IDENTIFICATION from backend with synthetic profile values and enter the password at the hidden prompt.

Start the backend with python -m uvicorn main:app --host 127.0.0.1 --port 8000. From app, run flutter pub get and flutter run with API_BASE_URL supplied via --dart-define if the client does not share the host loopback. Use the Android emulator's host alias for local debugging.

## Testing

Run python -m pytest from backend and flutter test from app. Tests use synthetic fixtures. The optional PostgreSQL regression suite uses the dedicated loopback database described in [Security Assessment](docs/security/ASSESSMENT.md).

## My Contributions

Jonathan García contributed as a developer and project manager. Individual code contributions include password validation and regression tests, role assignment fixes, purchase evidence, volume discounts and Flutter UI. See [the original integration PRs](https://github.com/JoseProano/amazonfish-aquaculture-platform/pulls?q=is%3Apr+author%3AGarciaJonathan01). The subsequent portfolio hardening work was prepared with Codex assistance.

## Original Development Team

- Jonathan García — Developer and Project Manager
- José Proaño — Developer and Software Architect

## Known Limitations

Self-service recovery is unavailable. Role and account status are checked against the current database on authenticated requests. External deployment and storage integrations require separate validation and permission. Redistribution and asset rights are pending confirmation.
