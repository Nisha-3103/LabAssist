# LabAssist

Static equipment-fault desk, currently version 2.0.1. Ticket data is stored in browser local storage; this is a training demo, not a shared production register. No npm dependencies or Docker are required.

## Run locally

From the repository root:

```bash
python3 -m http.server 8000 --bind 127.0.0.1 --directory site
node --test tests/tickets.test.js
```

Open `http://localhost:8000/`. The demo starts with six tickets; the open-high-priority total is two. The health JSON is a static reachability marker, not a backend health check.

## GitHub Actions Setup

The `LabAssist CI` workflow runs tests and offline Terraform checks on pull requests and pushes to `main`. A push to `main` packages `site/` as an immutable version/build ZIP, uploads it and its checksum to the private `artifacts` Blob container, updates `latest.txt`, then invokes the VM deploy script with Azure Run Command. The VM retains releases under `/opt/labassist-deploy/releases/`.

Configure these repository or environment variables:

- `AZURE_CLIENT_ID`
- `AZURE_TENANT_ID`
- `AZURE_SUBSCRIPTION_ID`
- `AZURE_RESOURCE_GROUP`
- `AZURE_VM_NAME`

Configure a protected GitHub Environment named `labassist-production` with required reviewers. The Azure OIDC identity must be allowed to upload/download from the `artifacts` container and run commands on the LabAssist VM. The VM's attached managed identity must be able to read release blobs. Pull request jobs do not receive Azure tokens.

Because the deployment jobs use this environment, the Entra federated credential must trust the environment subject `repo:Nisha-3103/LabAssist:environment:labassist-production`. The previous branch-bound subject will not match; have the trainer update the pre-provisioned trust rather than creating a new identity.

## Manual Rollback

Open **Actions → LabAssist CI → Run workflow**, select the `main` branch, and enter the exact `version` and `build` ID of a retained release. The workflow verifies the ZIP checksum and matching VM release, updates `latest.txt`, invokes the VM rollback script, and checks for a successful version/build marker. It does not rebuild the release or run Terraform.

If the selected build is not already present under `/opt/labassist-deploy/releases/`, deploy that exact version/build first. Configure the `labassist-production` environment approval before using this workflow.

## Current Scope

Terraform currently validates offline in CI; the workflow does not provision infrastructure. Prometheus/Grafana configuration, exported dashboards/alerts, and assessment evidence are not included yet.
