# LabAssist

Static equipment-fault desk application. Ticket data is stored in browser local storage. This is a training demo, not a shared production register.

Production currently runs version **2.0.0**. Version 2.0.1 is blocked from production deployment.

## Run locally

Start the application:

    python3 -m http.server 8000 --bind 127.0.0.1 --directory site

Run tests:

    node --test tests/tickets.test.js

Open http://localhost:8000/.

## GitHub Actions CI/CD

The LabAssist CI workflow runs on pull requests and pushes to main.

- Test: application tests and syntax checks.
- Terraform: formatting and configuration validation.
- Package: version/build ZIP and SHA-256 checksum.
- Deployment: runs only on pushes to main after required jobs succeed.

## SSH configuration

Configure these GitHub Secrets:

- LABASSIST_SSH_HOST
- LABASSIST_SSH_USER
- LABASSIST_SSH_PRIVATE_KEY
- LABASSIST_SSH_KNOWN_HOSTS

The workflow uses SSH and SCP to transfer release files to the Azure VM. The protected GitHub Environment is named labassist-production.

## Deployment safety

The workflow validates the checksum, version and build ID, captures the current production release, and checks its health before deployment.

Version 2.0.1 is explicitly blocked.

Retained releases are stored under:

    /opt/labassist-deploy/releases/

## Automatic rollback

If deployment fails after the previous release is captured, the workflow attempts automatic rollback and verifies the restored version, build and target directory.

A cleanup step removes only the staging directory for that workflow run.

### Isolated GitHub Actions rollback demonstration

A separate workflow, `rollback-demo.yml`, demonstrates automatic rollback in an isolated GitHub-hosted runner.

| Stage | Result |
|---|---|
| Version 1 deployment | SUCCESS |
| Version 2 deployment | SIMULATED FAILURE |
| Health check | FAILED AS EXPECTED |
| Automatic rollback | SUCCESS |
| Version 1 recovery | VERIFIED |

The demonstration switches the active release to Version 2, detects its failed health check, and restores the previously healthy Version 1.

**Scope:** This is an isolated simulation. It does not deploy, modify, or roll back the Azure production application.

## Current scope

The application is a static frontend using browser local storage. Terraform is validated in CI but is not used to provision infrastructure by this workflow. VM monitoring is maintained separately.
