# AmazonFish security assessment

## Security Assessment

Scope covers the academic main branch and its local portfolio edition. The original develop history includes the team's earlier password policy, roles, payment evidence and regression work. The changes listed below are the later portfolio preparation performed with Codex assistance. The original team and contribution links are in the README.

## Security Findings

| ID | Category and severity | Cause and impact | Portfolio remediation and files | Status |
| --- | --- | --- | --- | --- |
| AUTH-01 | Account recovery, high | Profile data was treated as proof of control, allowing account takeover. | The old endpoint responds uniformly with HTTP 410 and performs no lookup or write. Flutter shows availability without requesting profile data. See backend/routers/auth.py and app/lib/screens/login_screen.dart. A recovery regression checks the stored hash and response consistency. | Insecure path removed. Verified-channel recovery is pending. |
| AUTH-02 | Token validation, high | A built-in signing key could be reused and expired claims were not mandatory. | backend/security.py requires a random 32-byte hex key and validates issuer, audience, subject, signature and expiry with HS256. The default lifetime is 30 minutes. backend/tests/test_security_config.py covers startup and JWT rejection. | Implemented |
| CONFIG-01 | Configuration, medium | Runtime URLs referred to the original team's deployments, and CORS accepted every origin with credentials. | backend/.env.example and backend/main.py use explicit origins and example-only local settings. Flutter API defaults use loopback. Password hashes now use direct bcrypt with cost 12. Existing bcrypt hashes are accepted. New password validation enforces the bcrypt byte limit. | Implemented |
| ACCESS-01 | Authorization and uploads, high | Role and ownership checks protect confidential purchase evidence. Cross-user and file-validation regressions matter for that data. | Existing API regressions cover invalid access, role checks, private file downloads and rejected files. Local application tests use synthetic records and mock storage. | External storage policy requires separate verification |
| CI-01 | Supply chain and deployment, high | The old workflow could publish to the team's services or invoke its secrets. | .github/workflows/portfolio-ci.yml runs backend and Flutter tests, Python dependency auditing and Gitleaks with SHA-pinned actions, read-only contents permission and no deployments. Team-specific configuration, release scripts and integration settings were removed from the worktree. | Remote execution has not been enabled |
| DEP-01 | Dependencies, high | Advisory-matched versions were present in the HTTP, image and token stacks. | backend/requirements.txt and app/pubspec.lock record the tested dependency sets. Python changes include FastAPI, bcrypt, PyJWT, python-multipart, Pillow, python-dotenv and AnyIO. | See Security Testing |

| AUTH-05 | Privileged provisioning, high | The historical setup script created an administrator using a fixed password. | backend/provision.py accepts only local database destinations, prompts for a password, hashes it and rejects duplicate profiles. The old script is excluded from the portfolio history. | Implemented locally |

## Remediation Summary

The team history and credits are retained wherever compatible with removing deployment configuration and sensitive values. The portfolio workflow runs without the original team's infrastructure. No email provider or hosted deployment was configured.

## Security Testing

Run the full backend suite from backend with python -m pytest. From app, use Flutter 3.38.9 and run flutter test. The isolated PostgreSQL regression fixture requires a dedicated local database named amazonfish_portfolio_test and role portfolio_test on 127.0.0.1. Set AMAZONFISH_TEST_POSTGRES_URL only for that dedicated database and run python -m pytest tests/test_sql_injection.py. The fixture creates and drops test tables.

### Local results

- Backend and API regressions with SQLite on Python 3.11.9: **268 passed**. Authorization checks include live role revocation and privileged operations. Upload and attachment tests use mock storage.
- PostgreSQL 18 on IPv4 loopback: **30 passed**, including the existing SQL injection and ownership suite plus JWT, authorization and provisioning cases. PostgreSQL UUID columns and their foreign keys use matching ORM types.
- Flutter 3.38.9 and Dart 3.10.8: **217 passed**. The lockfile was reconciled with the pinned SDK. No Android hardware or signed package was tested.
- OSV reported no matches for 46 installed Python packages and 77 Pub lockfile versions. Bandit reported no findings at medium or higher severity and confidence. Ruff's undefined-name check passed.
- Gitleaks returned no findings for the rewritten candidate history. The audit copy still contains the upstream references. An offline commit map records the original and rewritten SHA identifiers.

Restrict the user and role APIs to the appropriate staff roles. Mutations to people, product inventory and suppliers require administration. A regular customer cannot create an order for another account. Staff operations, customer ownership and file validation are checked server-side.

### Final portfolio review

The backend installed from a Git-exported copy with Python 3.11.9 and passed pip check, local SQLite startup, explicit administrator provisioning, login, role checks and the disabled recovery response. The same export passed 268 SQLite tests and 30 focused PostgreSQL 18 regressions. The PostgreSQL subset includes the original SQL injection regressions and tests for JWTs, access control and local provisioning. Flutter 3.38.9 installed an unchanged lockfile with --enforce-lockfile and passed 217 tests. The workflow remains local and references public tool distributions. It has no deployment jobs or original team credentials.

The Flutter template launcher images were compared against the upstream files. Their license notice is in the repository. License and authorization for the shared academic code remain pending.

## Known Limitations

Self-service recovery needs a proven recovery channel before it can be restored. Design a random, single-use token with a short expiry, persist only its hash and enforce uniform responses and rate limits. The API resolves user and role status from the database after signature validation. Login rate limits and hosted infrastructure controls need further review. Hosted storage, Android device behavior and deployment remain outside the local evidence. Redistribution permission must be recorded before publication.
