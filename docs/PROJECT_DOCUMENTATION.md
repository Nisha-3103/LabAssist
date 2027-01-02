# LabAssist – Technical Project Documentation

## 1. Project Overview

LabAssist is a web application deployment project that implements automated infrastructure provisioning, continuous integration, continuous deployment and deployment recovery using Terraform, GitHub Actions and Microsoft Azure.

The primary objective is to establish a repeatable and controlled deployment process with release validation, secure access, health verification and rollback protection.

## 2. Project Objectives

- Automate application deployment.
- Use Infrastructure as Code for Azure infrastructure.
- Implement CI/CD using GitHub Actions.
- Validate application releases before deployment.
- Maintain previous application releases for recovery.
- Implement automatic rollback after deployment failure.
- Protect production deployment credentials.
- Validate deployment scripts and workflows.

## 3. Technology Stack

| Technology | Purpose |
|---|---|
| Microsoft Azure | Cloud infrastructure |
| Azure Virtual Machine | Application hosting |
| Terraform | Infrastructure as Code |
| Git and GitHub | Source control |
| GitHub Actions | CI/CD automation |
| Bash | Deployment and rollback scripting |
| SSH | Secure remote access |
| SCP | Secure release file transfer |
| Nginx | Web server |
| ShellCheck | Shell script static analysis |
| actionlint | GitHub Actions workflow validation |

## 4. Project Architecture

The project uses GitHub Actions to validate and package application releases before transferring approved release files to the Azure Virtual Machine.

### Deployment architecture

1. Developer pushes code to GitHub.
2. GitHub Actions starts the CI/CD workflow.
3. Automated validation and tests execute.
4. Terraform configuration is validated.
5. Application release files are packaged.
6. Release metadata and checksum are verified.
7. GitHub Actions connects to the Azure VM using SSH.
8. Release files are transferred using SCP.
9. Deployment scripts manage the release.
10. Deployment health is verified.
11. If deployment fails, the workflow attempts automatic rollback.

## 5. Infrastructure Provisioning

Terraform configurations are maintained in the `infra/` directory.

The infrastructure configuration is divided into:

- `main.tf` – main infrastructure configuration.
- `providers.tf` – provider configuration.
- `backend.tf` – Terraform backend configuration.
- `network.tf` – network configuration.
- `nic.tf` – network interface configuration.
- `security.tf` – network security configuration.
- `vm.tf` – virtual machine configuration.
- `variables.tf` – input variable definitions.

The `backend-bootstrap/` directory contains the separate backend bootstrap configuration.

Terraform is validated through the CI/CD process. Infrastructure provisioning is kept separate from the application deployment workflow.

## 6. Continuous Integration and Deployment

The primary workflow is:

`.github/workflows/ci-cd.yml`

The workflow supports:

- Repository checkout.
- Application validation and testing.
- Terraform validation.
- Release packaging.
- Version and build identification.
- Checksum verification.
- Secure SSH/SCP deployment.
- Production deployment protection.
- Failure handling and rollback.

The production deployment job is restricted to pushes to the main branch and uses the protected GitHub Environment named `labassist-production`.

Pull request validation does not automatically deploy to production.

## 7. Deployment Automation

Deployment logic is maintained in:

`scripts/labassist-deploy.sh`

The deployment process includes:

1. Validate deployment inputs.
2. Check release version and build metadata.
3. Validate the release package.
4. Prepare the release directory.
5. Manage the active application release.
6. Verify the deployment.
7. Retain previous releases for recovery.

Release directories are maintained under:

`/opt/labassist-deploy/releases/`

The staging cleanup process is restricted to the staging directory associated with the workflow run.

## 8. Automatic Rollback

Rollback logic is maintained in:

`scripts/labassist-rollback.sh`

When a deployment fails after the previous production release has been captured, the CI/CD workflow attempts to restore the previous release.

The rollback process includes:

1. Identify the previously active release.
2. Validate the release version and build.
3. Validate the expected release directory.
4. Restore the previous release.
5. Verify the restored version and build.
6. Verify the target directory and recovery state.

Deployment and rollback scripts include release path validation to reduce the risk of operating on unintended directories.

Production deployment of version `2.0.1` is explicitly blocked.

## 9. GitHub Actions Rollback Demonstration

A separate workflow is maintained at:

`.github/workflows/rollback-demo.yml`

This workflow demonstrates rollback using temporary release directories on a GitHub-hosted runner.

### Demonstration results

| Stage | Result |
|---|---|
| Version 1 deployment | SUCCESS |
| Version 2 deployment | SIMULATED FAILURE |
| Health check | FAILED AS EXPECTED |
| Automatic rollback | SUCCESS |
| Version 1 recovery | VERIFIED |

The workflow initially activates Version 1, attempts to activate Version 2, detects the simulated failed health check and restores Version 1.

**Important:** This is an isolated rollback simulation. It does not deploy Version 2 or perform a real rollback on the Azure production VM.

## 10. Security Measures

The project uses the following security measures:

- SSH authentication using a dedicated deployment key.
- GitHub repository secrets for deployment credentials.
- Verified SSH host key configuration.
- Protected GitHub production environment.
- Restricted production deployment trigger.
- Release version and build validation.
- Checksum validation.
- Deployment path validation.
- Explicit blocking of version `2.0.1`.

Private keys, access tokens and other credentials must never be committed to the repository.

Terraform state files and sensitive variable files must also be excluded from public source control.

## 11. Testing and Validation

The project includes automated tests under:

`tests/tickets.test.js`

The following validation tools were used:

| Validation | Result |
|---|---|
| Deployment script Bash syntax | PASSED |
| Rollback script Bash syntax | PASSED |
| ShellCheck | PASSED |
| CI/CD workflow actionlint | PASSED |
| Rollback demo actionlint | PASSED |
| Git diff whitespace validation | PASSED |
| Local rollback simulation | PASSED |
| GitHub rollback demonstration | PASSED |

## 12. Production Verification

The following read-only checks were performed on the Azure VM.

| Verification | Observed result |
|---|---|
| Production version | 2.0.0 |
| Production build | local |
| Website HTTP response | 200 |
| Deployment timer | disabled |
| `/version` endpoint | HTTP 404 |
| `/health` endpoint | HTTP 404 |

The website returned HTTP 200, confirming that Nginx served the website successfully.

The `/version` and `/health` paths returned Nginx 404 responses. These endpoints were therefore not verified as available application endpoints.

No production deployment or rollback was performed during the demonstration.

## 13. Repository Structure

```text
LabAssist_Application/
|
|-- .github/
|   |-- workflows/
|       |-- ci-cd.yml
|       |-- rollback-demo.yml
|       |-- runner-test.yml
|
|-- backend-bootstrap/
|   |-- main.tf
|   |-- providers.tf
|
|-- infra/
|   |-- main.tf
|   |-- backend.tf
|   |-- network.tf
|   |-- nic.tf
|   |-- security.tf
|   |-- vm.tf
|   |-- providers.tf
|   |-- variables.tf
|
|-- scripts/
|   |-- labassist-deploy.sh
|   |-- labassist-rollback.sh
|
|-- tests/
|   |-- tickets.test.js
|
|-- docs/
|   |-- PROJECT_DOCUMENTATION.md
|
|-- README.md
14. Current Scope and Limitations
- Terraform configuration is validated in CI; infrastructure provisioning is separate from the application deployment workflow.
- The GitHub rollback demonstration is isolated and does not modify Azure production.
- Production remains on version 2.0.0.
- The /version and /health endpoints returned 404 during final verification and require separate endpoint/configuration investigation if they are required operationally.
- The deployment timer remains disabled.
- Production deployment must be reviewed and explicitly authorized before execution.
15. Conclusion
LabAssist demonstrates an automated cloud application deployment approach using Terraform, Azure, GitHub Actions, SSH and Bash scripting.

The project includes infrastructure configuration, CI/CD validation, secure deployment automation, release management and rollback logic.

The isolated GitHub Actions demonstration successfully verified failure detection and recovery to a previously healthy release.

The final production checks confirmed that the Azure website was responding and that the production version remained 2.0.0.

The project establishes a foundation for controlled, repeatable and recoverable application deployments.
