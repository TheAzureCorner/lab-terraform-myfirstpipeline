# ⚙️ Setup

The pipeline needs a few things in place before its first run. One script does all of it, so you can get straight to the fun part: **CI/CD**. 🚀

---

## ✅ Before you start

- ☁️ You're **Owner** on an Azure subscription (the script creates role assignments).
- 😺 You've forked the repo and cloned your fork.
- 💻 You have **PowerShell 7**, **Azure CLI**, **GitHub CLI** and **Git** - or you're using [Azure Cloud Shell](https://shell.azure.com) in PowerShell mode, where they're all pre-installed.

---

## ▶️ Run it

From the root of your clone:

```powershell
az login          # sign in to Azure
gh auth login     # sign in to GitHub
./scripts/bootstrap.ps1
```

The script shows you the subscription and repo it's about to use and asks before it changes anything. Then you'll be asked for a **VM password** - remember it, you'll need it to log in to the VM later.

> [!TIP]
> Re-running the script is safe. Anything that already exists is reused, so if something fails part-way, just fix it and run it again.

### 🎛️ Options

| Option | What it does |
| --- | --- |
| `-Location westeurope` | Use a different Azure region (default `uksouth`) |
| `-GeneratePassword` | Create a strong VM password for you and show it once |
| `-GitHubRepo owner/name` | Set the repo if it can't be worked out from `git remote` |
| `-Force` | Skip the "are you sure?" prompt |
| `-Remove` | Delete everything the script created |

---

## 🔍 What just happened?

<details>
<summary><b>Click to see everything the script set up, and why</b></summary>

| | Created | Why |
| --- | --- | --- |
| 📦 | Azure resource providers registered | The azurerm v5 provider no longer registers them for you |
| 🗄️ | Resource group `rg-tfstate-myfirstpipeline` with a storage account and `tfstate` container | Terraform's **state** - its memory of what it built. Both pipeline jobs read and write it |
| 🔒 | Storage hardening: no public access, HTTPS only, **storage keys disabled**, versioning, soft delete, delete lock | State can contain secrets, such as the VM password. Only Microsoft Entra ID sign-ins can read it, and mistakes can be rolled back |
| 🪪 | Managed identity `id-myfirstpipeline-github` | The "user" GitHub Actions signs in to Azure as |
| 🤝 | 3 federated credentials: pull requests, the `main` branch, the `production` environment | **OIDC**: Azure trusts short-lived tokens from *your repo only*. No passwords or client secrets anywhere |
| 🔐 | Contributor on the subscription, Storage Blob Data Contributor on the state container | Lets the pipeline create the lab resources and read/write state |
| ✏️ | `storage_account_name` set in `terraform/backend.tf` | Points Terraform at your state |
| 😺 | GitHub variables `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | Tell the pipeline which identity, tenant and subscription to use. These are IDs, not secrets |
| 🔑 | GitHub secret `ADMIN_PASSWORD` | The VM password, passed to Terraform as `TF_VAR_admin_password` |
| ⏸️ | GitHub environment `production`: you as required reviewer, `main` branch only | The **approval gate** - nothing deploys until you say so |

Want to read the commands? [scripts/bootstrap.ps1](../scripts/bootstrap.ps1) has a comment on every block.

</details>

---

## 🙋 No GitHub CLI?

The script still sets up Azure and prints the values you need. Add them in your repo:

1. **Settings ➜ Secrets and variables ➜ Actions ➜ Variables**: add `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID`.
2. **Settings ➜ Secrets and variables ➜ Actions ➜ Secrets**: add `ADMIN_PASSWORD`.
3. **Settings ➜ Environments ➜ New environment** `production`: tick **Required reviewers** and add yourself. Under **Deployment branches and tags**, choose **Selected branches** and add `main`.

---

## 💻 Running Terraform locally (optional)

Storage keys are turned off, so your own account needs permission to read the state:

```powershell
$sa = az storage account list -g rg-tfstate-myfirstpipeline --query "[0].id" -o tsv
az role assignment create --assignee (az ad signed-in-user show --query id -o tsv) `
  --role "Storage Blob Data Contributor" --scope "$sa/blobServices/default/containers/tfstate"
```

---

## 🧹 Clean up

When you've finished the lab:

1. 💣 Run the pipeline with **Destroy all lab resources** ticked and approve it.
2. 🧹 Then remove the setup:

```powershell
./scripts/bootstrap.ps1 -Remove
```

> [!WARNING]
> Do step 1 first. `-Remove` deletes the state, so Terraform would no longer know about any VM or Bastion that's still running.

---

## 🆘 Troubleshooting

| Problem | Fix |
| --- | --- |
| `You are not signed in to Azure` | Run `az login` (in Cloud Shell you already are) |
| `AuthorizationFailed` while granting access | You need **Owner** (or User Access Administrator) on the subscription |
| `Could not add you as a reviewer` | Private repos need GitHub Pro/Team for environment approvals - make your fork public |
| `AADSTS700213` in the pipeline | The repo name changed since setup - re-run the script |
| Pipeline `AuthorizationFailed` right after setup | Azure permissions can take a few minutes - re-run the job |
| Script blocked on Windows | Run `Unblock-File ./scripts/bootstrap.ps1`, or use `pwsh -ExecutionPolicy Bypass -File ./scripts/bootstrap.ps1` |

---

✅ All set? Head back to the [readme](../readme.md) and open your first pull request. 🚀
