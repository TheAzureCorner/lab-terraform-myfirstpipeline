# My First Pipeline: Terraform CI/CD on Azure with GitHub Actions

A hands-on lab for people new to Terraform. You will build a small but realistic Azure environment - a Windows Server 2025 VM reachable only through Azure Bastion - and deploy it the way production teams do: **pull request → automated checks and plan → human approval → apply**.

Everything follows current HashiCorp and Microsoft guidance: OpenID Connect instead of stored secrets, least-privilege identities, remote state with Entra ID auth, pinned versions and an approval gate.

---

## What you will learn

- How a **CI/CD pipeline** for infrastructure is structured, and why CI (checks + plan) and CD (apply) are separate.
- How to read a **Terraform plan** and approve or reject it.
- How GitHub Actions signs in to Azure with **OIDC** - no passwords or client secrets in GitHub.
- Why **remote state** matters and how to secure it.
- How **least privilege** works in practice: a read-only identity for PRs, a deploy identity that only works after approval.
- The **HashiCorp style guide** layout for a Terraform project.

---

## What gets deployed

```text
┌──────────────────────────── rg-myfirstpipeline-dev ─────────────────────────────┐
│                                                                                  │
│   vnet-myfirstpipeline-dev (10.0.0.0/16)                                         │
│   ┌───────────────────────────────┐      ┌──────────────────────────────────┐    │
│   │ snet-vm (10.0.1.0/24)         │      │ AzureBastionSubnet (10.0.2.0/26) │    │
│   │ + NSG: RDP from Bastion only  │      │                                  │    │
│   │                               │ RDP  │   Azure Bastion (Basic)          │    │
│   │   Windows Server 2025 VM  ◄───┼──────┼── + public IP ◄──── your browser │    │
│   │   no public IP                │      │                                  │    │
│   └───────────────────────────────┘      └──────────────────────────────────┘    │
└──────────────────────────────────────────────────────────────────────────────────┘
```

| Resource | Notes |
| --- | --- |
| Resource group | Holds everything; delete it and the lab is gone. |
| Virtual network + 2 subnets | One for the VM, one dedicated to Bastion. |
| Network security group | Allows RDP to the VM **only** from the Bastion subnet. |
| Azure Bastion (Basic) + public IP | Browser-based RDP. The VM never gets a public IP. |
| Network interface | Private IP only. |
| Windows Server 2025 Datacenter: Azure Edition VM | Trusted Launch (Secure Boot + vTPM), automatic platform patching, Standard SSD, boot diagnostics. |

---

## The pipeline at a glance

```mermaid
flowchart LR
    PR[Pull request] --> CI1["CI: fmt · validate · lint · plan<br/>(read-only identity)"]
    CI1 --> Review[Review plan in job summary]
    Review --> Merge[Merge to main]
    Merge --> CI2["CI: plan<br/>(read-only identity)"]
    CI2 --> Gate{{"Approval<br/>production environment"}}
    Gate -->|Approve| CD["CD: re-plan · compare · apply<br/>(deploy identity)"]
    Gate -->|Reject| Stop[Nothing changes]
```

- Pull requests **never** deploy. They only prove the change is valid and show what it would do.
- Merges to `main` plan again, then wait for you to approve before anything changes in Azure.
- If a plan shows **no changes**, the CD job is skipped - no pointless approvals.

Want every line explained? See [docs/pipeline.md](docs/pipeline.md).

---

## What it costs

Approximate UK South pay-as-you-go prices (December 2026). Check the [Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/) for your region.

| Resource | Approx. cost |
| --- | --- |
| Azure Bastion Basic | £0.14 / hour |
| VM `Standard_B2as_v2` (Windows) | £0.07 / hour |
| Public IP, disk, state storage | a few pence / day |
| **Total while deployed** | **≈ £0.22 / hour (≈ £5 / day)** |

> **Destroy the lab when you finish each session** (Walkthrough step 6). Bastion is charged while it exists, even if nobody is connected.

---

## Prerequisites

| You need | Why |
| --- | --- |
| Azure subscription where you are **Owner** | Setup creates role assignments. A free or pay-as-you-go subscription is fine. |
| GitHub account and a copy of this repo | Fork or "Use this template". Make it **public**, or use GitHub Pro/Team/Enterprise for private repos - environment approvals need one of these. |
| A browser | Setup runs in [Azure Cloud Shell](https://shell.azure.com); the pipeline runs in GitHub. |
| *(Optional)* local tools | [VS Code](https://code.visualstudio.com/) + [HashiCorp Terraform extension](https://marketplace.visualstudio.com/items?itemName=HashiCorp.terraform), [Terraform 1.17+](https://developer.hashicorp.com/terraform/install), [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), [TFLint](https://github.com/terraform-linters/tflint). Windows: `winget install Hashicorp.Terraform Microsoft.AzureCLI`. |

---

## Repository layout

Pipeline, Terraform and documentation each live in their own folder. The Terraform files follow the [HashiCorp style guide](https://developer.hashicorp.com/terraform/language/style#file-names), with resources grouped by purpose.

```text
.
├── .github/
│   ├── workflows/deploy.yml     # The CI/CD pipeline
│   └── dependabot.yml           # Weekly PRs to keep actions and the provider up to date
├── docs/
│   ├── setup.md                 # One-off Azure and GitHub setup
│   └── pipeline.md              # Line-by-line pipeline walkthrough
├── terraform/
│   ├── backend.tf               # Where state lives  <- the only file you must edit
│   ├── terraform.tf             # Terraform + provider versions and provider settings
│   ├── locals.tf                # Naming, address ranges and tags
│   ├── main.tf                  # Resource group
│   ├── network.tf               # VNet, subnets, NSG
│   ├── bastion.tf               # Azure Bastion + public IP
│   ├── compute.tf               # NIC + Windows VM
│   ├── variables.tf             # Inputs, with validation
│   ├── outputs.tf               # Values shown after deployment
│   ├── .terraform.lock.hcl      # Exact provider versions + checksums (commit this)
│   └── .tflint.hcl              # Linter rules, including Azure-specific checks
├── .gitignore
└── readme.md
```

---

## Setup

Follow **[docs/setup.md](docs/setup.md)** once. When you are done you should be able to tick all of these:

- [ ] Resource providers registered
- [ ] State storage account and `tfstate` container created
- [ ] `plan` and `apply` managed identities created, with federated credentials for your repo
- [ ] Role assignments in place
- [ ] `REPLACE_ME` in [terraform/backend.tf](terraform/backend.tf) swapped for your storage account name (on a branch)
- [ ] Repository variables: `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID`, `AZURE_PLAN_CLIENT_ID`, `AZURE_APPLY_CLIENT_ID`
- [ ] Repository secret: `ADMIN_PASSWORD`
- [ ] `production` environment with you as a required reviewer, limited to `main`

---

## Walkthrough

### 1. Open your first pull request (CI)

Push the `terraform/backend.tf` change on a branch:

```bash
git switch -c configure-backend
git add terraform/backend.tf
git commit -m "Point Terraform at remote state"
git push -u origin configure-backend
```

Open a pull request into `main`. The **CI - validate and plan** check starts automatically.

1. Click **Details** next to the check, then **Summary**.
2. Read the Terraform plan. You should see `Plan: 10 to add, 0 to change, 0 to destroy.`
3. Notice there is no CD job - pull requests never deploy.

> **Good habit:** protect `main` so nothing merges without a green CI run. **Settings → Rules → Rulesets → New branch ruleset**, target `main`, tick **Require a pull request before merging** and **Require status checks to pass**, and add `CI - validate and plan`.

### 2. Merge and approve (CD)

Merge the pull request. In the **Actions** tab, open the new run:

1. **CI - validate and plan** runs again against `main`.
2. **CD - apply to production** shows **Waiting for review**.
3. Open the CI job summary and check the plan is what you expect.
4. Click **Review deployments**, tick `production`, add a comment, and **Approve and deploy**.

The deployment takes about 10 minutes (Bastion is the slowest part). When it finishes, the run shows a link to your resource group and the job summary lists the outputs.

### 3. Connect to the VM

1. Open the resource group link from the run (or the `resource_group_portal_url` output).
2. Open `vm-myfirstpipeline-dev` → **Connect** → **Connect via Bastion**.
3. Username `azureadmin`, password = your `ADMIN_PASSWORD` secret.

A Windows desktop opens in your browser. The VM has no public IP and its NSG only accepts RDP from Bastion.

### 4. Make a change the right way

Add an `owner` tag in [terraform/locals.tf](terraform/locals.tf):

```hcl
  tags = {
    environment = var.environment
    managed_by  = "terraform"
    owner       = "your-name"
    workload    = var.workload
  }
```

Open a pull request. The plan now shows `~ update in-place` for every resource - a tag-only change. Merge, review, approve. This loop - **branch → PR → plan → merge → approve → apply** - is the whole workflow.

### 5. See the guardrails work (optional)

| Try this | What stops it |
| --- | --- |
| Add extra spaces to `terraform/main.tf` and open a PR | **Check formatting** fails. Fix with `terraform -chdir=terraform fmt -recursive`. |
| Set `vm_size` to `Standard_B2s` | **Lint** flags it as a retired VM size. |
| Change `ADMIN_PASSWORD` to `password` | **Plan** fails the password validation rule. |
| Click **Reject** on a deployment | The CD job never runs; Azure is untouched. |

### 6. Destroy everything

1. **Actions → Terraform CI/CD → Run workflow**.
2. Branch `main`, tick **Destroy every resource in this configuration**, **Run workflow**.
3. The CI plan now shows `Plan: 0 to add, 0 to change, 10 to destroy.`
4. Approve the deployment. Destroying also needs approval, so nobody can wipe the environment by accident.

When you have completely finished the lab, also remove the setup resources - see **Clean up** in [docs/setup.md](docs/setup.md#clean-up-when-you-have-finished-the-lab).

---

## Run it locally (optional)

Useful for fast feedback before pushing. Leave `apply` to the pipeline - that is the point of CI/CD. You need the optional local access role from [docs/setup.md](docs/setup.md#optional---run-terraform-from-your-own-machine).

PowerShell:

```powershell
az login
$env:ARM_SUBSCRIPTION_ID   = az account show --query id -o tsv
$env:TF_VAR_admin_password = Read-Host -MaskInput "VM admin password"

cd terraform
terraform init
terraform fmt -check -recursive
terraform validate
tflint --init; tflint
terraform plan
```

Bash:

```bash
az login
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
read -rsp "VM admin password: " TF_VAR_admin_password && export TF_VAR_admin_password

cd terraform
terraform init
terraform fmt -check -recursive
terraform validate
tflint --init && tflint
terraform plan
```

---

## Best practices used in this lab

| Practice | Where | Guidance |
| --- | --- | --- |
| OIDC workload identity federation - no secrets for Azure sign-in | [deploy.yml](.github/workflows/deploy.yml), [setup.md](docs/setup.md) | [HashiCorp azurerm backend](https://developer.hashicorp.com/terraform/language/backend/azurerm), [Microsoft Learn](https://learn.microsoft.com/azure/developer/github/connect-from-azure-openid-connect) |
| Separate read-only (plan) and deploy (apply) identities | [setup.md](docs/setup.md) | [Microsoft IaC + GitHub Actions](https://learn.microsoft.com/devops/deliver/iac-github-actions) |
| Approval gate with a GitHub environment | [deploy.yml](.github/workflows/deploy.yml) | [Microsoft IaC + GitHub Actions](https://learn.microsoft.com/devops/deliver/iac-github-actions) |
| Remote state: Entra ID auth, keys disabled, versioning, soft delete, lock | [backend.tf](terraform/backend.tf), [setup.md](docs/setup.md) | [HashiCorp azurerm backend](https://developer.hashicorp.com/terraform/language/backend/azurerm) |
| Pinned Terraform, provider and lock file | [terraform.tf](terraform/terraform.tf), [.terraform.lock.hcl](terraform/.terraform.lock.hcl) | [HashiCorp style guide](https://developer.hashicorp.com/terraform/language/style#version-pinning) |
| Standard file layout, typed and described variables/outputs | [terraform/](terraform) | [HashiCorp style guide](https://developer.hashicorp.com/terraform/language/style) |
| `fmt`, `validate` and TFLint on every change | [deploy.yml](.github/workflows/deploy.yml), [.tflint.hcl](terraform/.tflint.hcl) | [HashiCorp style guide](https://developer.hashicorp.com/terraform/language/style#linting-and-static-code-analysis) |
| Input validation and sensitive variables via `TF_VAR_` | [variables.tf](terraform/variables.tf) | [HashiCorp style guide](https://developer.hashicorp.com/terraform/language/style#variables) |
| Plan files never uploaded; apply-time plan checked against the approved one | [deploy.yml](.github/workflows/deploy.yml) | [HashiCorp: plan files contain sensitive data](https://developer.hashicorp.com/terraform/language/style#gitignore) |
| Actions pinned to commit SHAs, Dependabot updates, minimal token permissions | [deploy.yml](.github/workflows/deploy.yml), [dependabot.yml](.github/dependabot.yml) | [GitHub security hardening](https://docs.github.com/actions/security-for-github-actions/security-guides/security-hardening-for-github-actions) |
| No public IP on the VM, Bastion, NSG, Trusted Launch, platform patching | [network.tf](terraform/network.tf), [bastion.tf](terraform/bastion.tf), [compute.tf](terraform/compute.tf) | [Azure VM security best practices](https://learn.microsoft.com/azure/virtual-machines/security-recommendations) |
| Consistent naming and tags | [locals.tf](terraform/locals.tf) | [Cloud Adoption Framework naming](https://learn.microsoft.com/azure/cloud-adoption-framework/ready/azure-best-practices/resource-naming) |

---

## Troubleshooting

| Symptom | Fix |
| --- | --- |
| **Check formatting** fails | Run `terraform -chdir=terraform fmt -recursive` and commit. |
| `terraform init` fails mentioning `REPLACE_ME` | Update [terraform/backend.tf](terraform/backend.tf) with your storage account name. |
| `AADSTS700213` or other sign-in errors | See the troubleshooting table in [docs/setup.md](docs/setup.md#troubleshooting). |
| CD job does not appear | Expected on pull requests and when the plan has no changes. CD runs only on `main`. |
| `The plan changed after it was approved` | Something changed in Azure between the two jobs. Re-run the workflow and review the new plan. |
| `Error acquiring the state lock` | Another run is using the state. Wait for it. Only use `terraform force-unlock` if you are certain no run is active. |
| `SkuNotAvailable` or quota errors | Change `vm_size` or `location` in [terraform/variables.tf](terraform/variables.tf). |
| Dependabot pull requests fail at **Initialise** | Expected: Dependabot runs cannot request Azure OIDC tokens. Review the version bump, merge it, and the `main` run will plan it with full access. |

---

## Next steps

When you are comfortable with the basics, work through the hands-on [exercises in the pipeline guide](docs/pipeline.md#9-exercises) - PR comments, security scanning, drift detection, a second environment and tests. Then try:

1. **Generate the VM password** with `random_password` and store it in Key Vault so no human ever sees it.
2. **Use modules** - try an [Azure Verified Module](https://azure.github.io/Azure-Verified-Modules/) in place of a hand-written resource.
3. **Go further** with [lab-terraform-workspace](https://github.com/TheAzureCorner/lab-terraform-workspace) for more advanced patterns.

---

> **Lab notice:** this is a learning environment. Before using the pattern for production, also consider private networking for the state account (private endpoint + self-hosted runners), resource-group-scoped deploy permissions, Azure Policy, and monitoring.
