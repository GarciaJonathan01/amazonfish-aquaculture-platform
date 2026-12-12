# AmazonFish Aquaculture Platform

## Project Overview

AmazonFish is a mobile application and REST API for managing aquaculture inventory, orders, sales, and purchase evidence.

## Academic Context

GR09 developed the project at Universidad de las Fuerzas Armadas ESPE. This portfolio edition is based on the [shared academic project](https://github.com/JoseProano/amazonfish-aquaculture-platform) and includes the original changes integrated from develop.

## Features

- Manage people, accounts, roles, suppliers, products, and inventory.
- Track orders, sales, purchase history, and configurable volume discounts.
- Upload product images and attach private payment evidence when storage is configured.

## Technology Stack

Flutter and Dart provide the mobile client. FastAPI and SQLAlchemy provide the REST API. The backend supports PostgreSQL and uses SQLite for local development and tests. Object storage is optional.

## Architecture

The Flutter client calls the REST API. The backend validates requests, checks roles and resource ownership, and stores business data in the database. When an authorized storage instance is configured, the backend mediates access to attachments.

## Security Controls

The API requires a per-environment signing key and validates short-lived HS256 JWTs. It checks current account and role status in the database on authenticated requests. Passwords are hashed with bcrypt. Explicit CORS configuration limits browser origins. Self-service password recovery is disabled until a channel can be verified.

## Getting Started

Use Python 3.11 and Flutter 3.38.9 with Dart 3.10.8. Start with an empty SQLite database or a dedicated PostgreSQL database on loopback. The backend creates its tables on first startup. The historical scripts in the database directory are for specific environments. A new local installation with storage disabled can start without them.

From the repository root:

    cd backend
    python -m venv .venv

Activate the environment with .venv\Scripts\Activate.ps1 on Windows PowerShell or source .venv/bin/activate on macOS or Linux. Then install the backend packages and copy .env.example to .env.

    python -m pip install -r requirements.txt

Generate a different signing key for each installation with python -c "import secrets; print(secrets.token_hex(32))" and place it in SECRET_KEY in .env. Keep the sample SQLite DATABASE_URL or supply a private loopback PostgreSQL URL. For work with a fresh local database, optionally create an administrator with the following command. Use synthetic profile data and enter the password at the prompt.

    python -m provision local-admin local-admin@example.invalid synthetic-id
    python -m uvicorn main:app --host 127.0.0.1 --port 8000

Open http://127.0.0.1:8000/api/docs to inspect the API. From app, install the locked packages and select one of the development targets your machine supports:

    flutter pub get --enforce-lockfile
    flutter run --dart-define=API_BASE_URL=http://127.0.0.1:8000

Use http://10.0.2.2:8000 for an Android emulator on the backend host. Add the actual origin to CORS_ORIGINS if using a browser target. Storage is opt-in. Leave storage keys blank unless you control the test instance.

## Testing

Run python -m pytest from backend and flutter test from app. The default backend suite uses an isolated SQLite database. The [Security Assessment](docs/security/ASSESSMENT.md) explains the separate PostgreSQL regression setup. Tests use synthetic data and mock object storage.

## Security Assessment

See the [Security Assessment](docs/security/ASSESSMENT.md) for findings, remediation, evidence, and residual risks. The proposed portfolio workflow runs only tests, dependency checks, and secret detection.

## My Contributions

I contributed as a developer and project manager. My original work included [password policies and SQL injection regression tests](https://github.com/JoseProano/amazonfish-aquaculture-platform/commit/e31b085bc935d39b022fcb249d2e3e3a14ddd512), [role assignment and mobile UI fixes](https://github.com/JoseProano/amazonfish-aquaculture-platform/commit/8eacb2d6ab8cad73870d6c8b7f48ea7e4ba3c93b), [authorization for payment evidence and purchase history](https://github.com/JoseProano/amazonfish-aquaculture-platform/commit/1901e466d46a391d7dc449397c4c5661a844d2cf), and [making Flutter tests blocking in CI](https://github.com/JoseProano/amazonfish-aquaculture-platform/commit/57c6deaa4afeeb70f65037a78be1926214e4ea19). I also contributed [configurable volume discounts](https://github.com/JoseProano/amazonfish-aquaculture-platform/commit/7a17dcf320549891db46e87ffc2e427099999153) and opened [integration pull requests](https://github.com/JoseProano/amazonfish-aquaculture-platform/pulls?q=is%3Apr+author%3AGarciaJonathan01). Later portfolio hardening and validation were prepared with Codex assistance and are documented separately.

## Original Development Team

- Jonathan García — Developer and Project Manager
- José Proaño — Developer and Software Architect

## Known Limitations

Self-service recovery remains disabled. Attachment behavior was tested with simulated storage. An independent storage deployment, real Android devices, and signed Android builds remain outside the verification scope. The application is an academic project. Redistribution permission for the project must be recorded before publication. See [third-party notices](THIRD_PARTY_NOTICES.md).
