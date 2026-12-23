# 🚀 My First Pipeline

[![Terraform CI/CD](https://github.com/TheAzureCorner/lab-terraform-myfirstpipeline/actions/workflows/deploy.yml/badge.svg)](https://github.com/TheAzureCorner/lab-terraform-myfirstpipeline/actions/workflows/deploy.yml)
![Terraform](https://img.shields.io/badge/Terraform-1.17-7B42BC?logo=terraform&logoColor=white)
![AzureRM](https://img.shields.io/badge/azurerm-5.x-0078D4?logo=microsoftazure&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/GitHub_Actions-OIDC-2088FF?logo=githubactions&logoColor=white)

Your first **CI/CD pipeline for infrastructure**. You'll deploy a Windows Server 2025 VM to Azure the way real teams do it: **pull request ➜ automatic checks ➜ human approval ➜ deploy**. No clicking around the portal, no passwords stored in GitHub.

---

## 🎯 What you'll learn

- 🔍 **CI** - automatically check every change and preview exactly what it will do
- 🚀 **CD** - deploy only after a human has reviewed and approved the plan
- 🔐 **OIDC** - let GitHub sign in to Azure without storing any secrets
- 🗄️ **Remote state** - why Terraform keeps its memory in Azure Storage
- 📐 **Terraform best practice** - pinned versions, a tidy file layout, validation and linting

---

## 🏗️ What gets deployed

```mermaid
flowchart LR
    U["🌐 Your browser"] -- "HTTPS" --> B
    subgraph RG["📦 rg-myfirstpipeline-dev"]
        subgraph S1["AzureBastionSubnet"]
            B["🛡️ Azure Bastion"]
        end
        subgraph S2["snet-vm · 🔒 NSG allows RDP from Bastion only"]
            V["🖥️ Windows Server 2025<br/>no public IP"]
        end
        B -- "RDP" --> V
    end

    classDef bastion fill:#dbeafe,stroke:#2563eb,color:#1e3a8a
    classDef vm fill:#dcfce7,stroke:#16a34a,color:#14532d
    class B bastion
    class V vm
```

A private VM you reach through **Azure Bastion** in your browser - it's never exposed to the internet.

---

## 🔄 How the pipeline works

```mermaid
flowchart LR
    A["🌱 Branch + commit"] --> B["📬 Pull request"]
    B --> C["🔍 CI: check & plan"]
    C --> D["🔀 Merge to main"]
    D --> E["🔍 CI: check & plan"]
    E --> F{"⏸️ Approve?"}
    F -- "✅ Yes" --> G["🚀 CD: deploy to Azure"]
    F -- "❌ No" --> H["🛑 Nothing changes"]

    classDef ci fill:#dbeafe,stroke:#2563eb,color:#1e3a8a
    classDef cd fill:#dcfce7,stroke:#16a34a,color:#14532d
    classDef gate fill:#fef9c3,stroke:#ca8a04,color:#713f12
    classDef stop fill:#fee2e2,stroke:#dc2626,color:#7f1d1d
    class C,E ci
    class G cd
    class F gate
    class H stop
```

- 📬 Pull requests **never** deploy - they only show what *would* change.
- ⏸️ Merging to `main` plans again, then **waits for you** to approve.
- 🔬 Curious how each line works? Read the [pipeline deep dive](docs/pipeline.md).

---

## 💷 What it costs

| Resource | Approx. UK South price |
| --- | --- |
| 🛡️ Azure Bastion Basic | £0.14 / hour |
| 🖥️ VM `Standard_B2as_v2` (Windows) | £0.07 / hour |
| 📦 Disk, public IP, state storage | pennies / day |
| **Total while deployed** | **≈ £0.22 / hour (≈ £5 / day)** |

> [!WARNING]
> Bastion costs money while it exists, even when nobody is connected. **Destroy the lab at the end of every session** (step 6 below).

---

## ✅ Prerequisites

| You need | Get it |
| --- | --- |
| ☁️ Azure subscription where you're **Owner** | A free or pay-as-you-go subscription works |
| 😺 GitHub account | [Fork this repo](https://github.com/TheAzureCorner/lab-terraform-myfirstpipeline/fork) and keep it **public** (private repos need GitHub Pro for approvals) |
| 💻 PowerShell 7, Azure CLI, GitHub CLI, Git | Windows: `winget install Microsoft.PowerShell Microsoft.AzureCLI GitHub.cli Git.Git` <br> macOS: `brew install powershell azure-cli gh git` |

> [!TIP]
> No installs allowed? [Azure Cloud Shell](https://shell.azure.com) (PowerShell mode) has everything ready to go.

---

## ⚡ Quick start

**1. 🍴 Clone your fork**

```powershell
git clone https://github.com/<you>/lab-terraform-myfirstpipeline.git
cd lab-terraform-myfirstpipeline
```

**2. ⚙️ Run the setup script**

```powershell
az login
gh auth login
./scripts/bootstrap.ps1
```

It creates the state storage and pipeline identity in Azure, configures your GitHub repo, and updates `terraform/backend.tf`. Want to know what it does? See [docs/setup.md](docs/setup.md).

**3. 🚀 Follow the walkthrough below**

---

## 🧭 Walkthrough

### 1️⃣ Open your first pull request (CI)

The script changed `terraform/backend.tf`. Ship it the proper way - on a branch:

```powershell
git switch -c configure-backend
git add terraform/backend.tf
git commit -m "Point Terraform at remote state"
git push -u origin configure-backend
```

Open a pull request on GitHub. The **🔍 CI - Check & Plan** check starts automatically.

1. Click **Details** ➜ **Summary**.
2. Read the plan: `Plan: 10 to add, 0 to change, 0 to destroy.` 🎉
3. Notice there's no deploy job - pull requests never change Azure.

### 2️⃣ Merge and approve (CD)

Merge the pull request, then open the **Actions** tab.

1. 🔍 **CI** runs again on `main`.
2. 🚀 **CD - Deploy** shows **⏸️ Waiting for review**.
3. Check the plan in the CI job's summary.
4. Click **Review deployments** ➜ tick `production` ➜ **Approve and deploy**.

☕ Bastion takes about 10 minutes. When it finishes, the job summary shows your outputs, including a link to the resource group.

### 3️⃣ Connect to your VM

1. Open the `resource_group_portal_url` link from the outputs.
2. Open `vm-myfirstpipeline-dev` ➜ **Connect** ➜ **Connect via Bastion**.
3. Username `azureadmin`, password = the one you gave the setup script.

🖥️ A Windows desktop opens in your browser.

### 4️⃣ Make a change

Add yourself as `owner` in [terraform/locals.tf](terraform/locals.tf):

```hcl
  tags = {
    environment = var.environment
    managed_by  = "terraform"
    owner       = "your-name"
    workload    = var.workload
  }
```

Branch ➜ commit ➜ pull request. The plan now shows `~ update in-place` - a safe, tag-only change. Merge, approve, done. **That loop is CI/CD.** 🔁

### 5️⃣ Break things on purpose 🧪

| Try this | What catches it |
| --- | --- |
| Add random spaces to `terraform/main.tf` | 🎨 **Check formatting** fails. Fix with `terraform -chdir=terraform fmt` |
| Change `vm_size` to `Standard_B2s` | 🧹 **Lint** flags a retired VM size |
| Change `location = var.location` to `location = var.oops` in `terraform/main.tf` | ✅ **Validate** fails - there's no `oops` variable |
| Click **Reject** instead of approve | 🛑 Nothing is deployed |

### 6️⃣ Clean up 🧹

1. **Actions** ➜ **🚀 Terraform CI/CD** ➜ **Run workflow** ➜ tick **💣 Destroy all lab resources** ➜ **Run**.
2. Approve the deployment - destroying needs approval too.
3. Finished with the lab for good? Remove the setup as well:

```powershell
./scripts/bootstrap.ps1 -Remove
```

---

## 📁 Repository layout

```text
.
├── .github/
│   ├── workflows/deploy.yml   🚀 the CI/CD pipeline
│   └── dependabot.yml         🤖 keeps versions up to date
├── docs/
│   ├── setup.md               ⚙️ what the setup script does
│   └── pipeline.md            🔬 the pipeline, line by line
├── scripts/
│   └── bootstrap.ps1          🪄 one-off Azure + GitHub setup
├── terraform/
│   ├── terraform.tf           📌 Terraform + provider versions
│   ├── backend.tf             🗄️ where state lives
│   ├── locals.tf              🏷️ names, address ranges, tags
│   ├── main.tf                📦 resource group
│   ├── network.tf             🌐 VNet, subnets, NSG
│   ├── bastion.tf             🛡️ Azure Bastion
│   ├── compute.tf             🖥️ the VM
│   ├── variables.tf           🎛️ inputs
│   ├── outputs.tf             📊 values shown after deploy
│   ├── .terraform.lock.hcl    🔒 exact provider versions (commit it!)
│   └── .tflint.hcl            🧹 lint rules
└── readme.md
```

<details>
<summary>💻 <b>Run Terraform on your own machine (optional)</b></summary>

Handy for quick feedback before you push. Leave `apply` to the pipeline - that's the point! You'll need [Terraform](https://developer.hashicorp.com/terraform/install) and read access to the state (see [docs/setup.md](docs/setup.md)).

```powershell
$env:ARM_SUBSCRIPTION_ID   = az account show --query id -o tsv
$env:TF_VAR_admin_password = Read-Host -MaskInput "VM password"

cd terraform
terraform init
terraform fmt -check
terraform validate
terraform plan
```

</details>

<details>
<summary>🛡️ <b>Best practices used in this lab</b></summary>

| Practice | Where |
| --- | --- |
| 🔐 OIDC sign-in - no Azure secrets stored in GitHub | [deploy.yml](.github/workflows/deploy.yml), [bootstrap.ps1](scripts/bootstrap.ps1) |
| ⏸️ Human approval before any change | `production` environment in [deploy.yml](.github/workflows/deploy.yml) |
| 🗄️ Remote state: no storage keys, versioning, soft delete, lock | [backend.tf](terraform/backend.tf), [bootstrap.ps1](scripts/bootstrap.ps1) |
| 📌 Pinned Terraform, provider and lock file | [terraform.tf](terraform/terraform.tf), [.terraform.lock.hcl](terraform/.terraform.lock.hcl) |
| 📐 HashiCorp file layout, typed and described variables and outputs | [terraform/](terraform) |
| 🎨 Format, ✅ validate and 🧹 lint on every change | [deploy.yml](.github/workflows/deploy.yml) |
| 🙈 Plan files never uploaded (they contain the VM password) | [deploy.yml](.github/workflows/deploy.yml) |
| 🔒 VM: no public IP, Bastion, NSG, Trusted Launch, auto-patching | [network.tf](terraform/network.tf), [compute.tf](terraform/compute.tf) |
| 🏷️ Consistent names and tags | [locals.tf](terraform/locals.tf) |

Sources: [HashiCorp style guide](https://developer.hashicorp.com/terraform/language/style) · [HashiCorp azurerm backend](https://developer.hashicorp.com/terraform/language/backend/azurerm) · [Microsoft: IaC with GitHub Actions](https://learn.microsoft.com/devops/deliver/iac-github-actions) · [Microsoft: OIDC for GitHub](https://learn.microsoft.com/azure/developer/github/connect-from-azure-openid-connect)

</details>

<details>
<summary>🆘 <b>Troubleshooting</b></summary>

| Problem | Fix |
| --- | --- |
| 🎨 **Check formatting** fails | Run `terraform -chdir=terraform fmt` and commit |
| `REPLACE_ME` error on **Init** | Run `./scripts/bootstrap.ps1` and commit `terraform/backend.tf` |
| `AADSTS700213` sign-in error | Repo name or branch doesn't match the identity - re-run the setup script |
| `AuthorizationFailed` | New permissions can take a few minutes - re-run the job |
| CD job never appears | Expected on pull requests - CD only runs on `main` |
| `Error acquiring the state lock` | Another run is busy - wait for it to finish |
| `SkuNotAvailable` | Change `vm_size` or `location` in [variables.tf](terraform/variables.tf) |
| 🤖 Dependabot pull requests fail at **Init** | Expected - Dependabot can't sign in to Azure. Merge it and `main` will plan it |

</details>

---

## 🏆 Next steps

Ready for more? Try the 🥉 Bronze, 🥈 Silver and 🥇 Gold challenges at the end of the [pipeline deep dive](docs/pipeline.md), then level up with [lab-terraform-workspace](https://github.com/TheAzureCorner/lab-terraform-workspace).

> [!NOTE]
> This is a learning lab. For production, also consider private networking for state, a separate read-only identity for pull requests, Azure Policy and monitoring.
