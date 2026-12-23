# 🔬 Pipeline deep dive

This guide walks through [.github/workflows/deploy.yml](../.github/workflows/deploy.yml) block by block. Open them side by side. 👀

---

## 🗺️ The big picture

| | 🔍 CI - Check & Plan | 🚀 CD - Deploy |
| --- | --- | --- |
| **Runs on** | Every pull request and every push to `main` | `main` only, after CI passes |
| **Waits for approval?** | No | ⏸️ Yes |
| **Changes Azure?** | ❌ Never | ✅ Yes |
| **Job** | Proves the change is valid and shows what it *would* do | Makes the change you approved |

How GitHub signs in to Azure without a password:

```mermaid
sequenceDiagram
    autonumber
    participant GH as 😺 GitHub Actions
    participant Entra as 🔐 Microsoft Entra ID
    participant Azure as ☁️ Azure

    GH->>Entra: Here's a signed token: "I'm repo X, branch main"
    Entra->>Entra: Does it match a federated credential? ✅
    Entra-->>GH: Short-lived Azure access token
    GH->>Azure: terraform plan / apply
```

No password or client secret exists anywhere. The token lasts minutes, and only works from the places you trusted in [setup](setup.md).

---

## 1️⃣ Triggers - *when does it run?*

```yaml
on:
  pull_request:
    branches: [main]
    paths: ["terraform/**", ".github/workflows/deploy.yml"]
  push:
    branches: [main]
    paths: ["terraform/**", ".github/workflows/deploy.yml"]
  workflow_dispatch:
    inputs:
      destroy:
        description: "💣 Destroy all lab resources"
        type: boolean
        default: false
```

| Trigger | When | What happens |
| --- | --- | --- |
| 📬 `pull_request` | A PR into `main` is opened or updated | CI only - shows the plan for review |
| 🔀 `push` | A commit lands on `main` (usually a merge) | CI, then CD after approval |
| 👆 `workflow_dispatch` | You click **Run workflow** | Same as a push. Tick 💣 to tear everything down |

💡 `paths` means editing the docs doesn't start a run - only Terraform or pipeline changes do.

---

## 2️⃣ Permissions - *least privilege*

```yaml
permissions:
  contents: read # read the code
  id-token: write # sign in to Azure with OIDC
```

Every run gets a `GITHUB_TOKEN`. Listing permissions turns everything else **off**. `id-token: write` doesn't let the job write to your repo - it only lets it ask for a sign-in token.

---

## 3️⃣ Settings shared by both jobs

```yaml
env:
  TF_VERSION: "1.17.3"
  TF_INPUT: false
  ARM_USE_OIDC: true
  ARM_CLIENT_ID: ${{ vars.AZURE_CLIENT_ID }}
  ARM_TENANT_ID: ${{ vars.AZURE_TENANT_ID }}
  ARM_SUBSCRIPTION_ID: ${{ vars.AZURE_SUBSCRIPTION_ID }}
  TF_VAR_admin_password: ${{ secrets.ADMIN_PASSWORD }}

defaults:
  run:
    working-directory: terraform
```

| Setting | Meaning |
| --- | --- |
| 📌 `TF_VERSION` | Every run uses exactly the same Terraform version |
| 🤖 `TF_INPUT: false` | Terraform fails instead of hanging if it would ask a question |
| 🔐 `ARM_*` | Tell Terraform to sign in with OIDC, as *this* identity, in *this* tenant and subscription |
| 🔑 `TF_VAR_admin_password` | Any `TF_VAR_name` becomes `var.name` in Terraform. The secret never appears on a command line, and GitHub hides it in logs |
| 📂 `working-directory` | Every command runs inside the `terraform/` folder |

💡 `vars.` are visible settings, `secrets.` are hidden. The IDs aren't secret - the federated credential is what protects them.

---

## 4️⃣ 🔍 The CI job

```yaml
  plan:
    name: 🔍 CI - Check & Plan
    runs-on: ubuntu-latest
```

`runs-on` gives you a fresh Linux machine from GitHub for every run. Then the steps run top to bottom - if one fails, the job stops:

| Step | Command | Why |
| --- | --- | --- |
| 📥 Checkout | `actions/checkout` | Gets your code onto the runner |
| 🔧 Set up Terraform | `hashicorp/setup-terraform` | Installs the pinned version |
| 🔧 Set up TFLint | `terraform-linters/setup-tflint` | Installs the linter |
| 🎨 Check formatting | `terraform fmt -check` | Code must be in standard style. Fix with `terraform fmt` |
| 🏗️ Init | `terraform init` | Downloads the provider and connects to remote state |
| ✅ Validate | `terraform validate` | Catches typos, wrong types and broken references |
| 🧹 Lint | `tflint` | Catches what validate can't, like retired VM sizes. Rules: [.tflint.hcl](../terraform/.tflint.hcl) |
| 📋 Plan | `terraform plan -out=tfplan` | Works out exactly what would change |
| 📝 Show plan | `terraform show tfplan` | Puts the plan on the job's **Summary** page so it's easy to review |

### 📋 Plan or 💣 plan destroy?

```yaml
      - name: 📋 Plan
        if: ${{ !inputs.destroy }}
        run: terraform plan -out=tfplan

      - name: 💣 Plan destroy
        if: ${{ inputs.destroy }}
        run: terraform plan -destroy -out=tfplan
```

`if:` decides whether a step runs. Only one of these two ever runs. On a normal push there's no `destroy` input at all, so the first one runs.

### 🔤 Reading a plan

| Symbol | Meaning |
| --- | --- |
| `+` | 🟢 create |
| `~` | 🟡 update in place |
| `-/+` | 🟠 destroy and re-create (watch out!) |
| `-` | 🔴 destroy |

---

## 5️⃣ ⏸️ The approval gate

```yaml
  apply:
    environment: production # ⏸️ pauses here until a reviewer approves
```

That one line is the gate. The `production` environment has **you** as a required reviewer, so GitHub pauses before the job starts and shows **Review deployments**. Nothing runs and no Azure token is issued until someone approves.

It's also an audit trail: the repo's **Deployments** page shows who approved what, and when. 🕵️

---

## 6️⃣ 🚀 The CD job

```yaml
  apply:
    name: 🚀 CD - Deploy
    needs: plan
    if: github.ref == 'refs/heads/main' && github.event_name != 'pull_request'
    environment: production
    concurrency: production
```

| Setting | Why |
| --- | --- |
| 🔗 `needs: plan` | CD only starts if CI passed |
| 🚦 `if:` | Never on pull requests - only on `main` |
| ⏸️ `environment` | The approval gate |
| 🚥 `concurrency` | One deployment at a time - two applies at once could corrupt state |

Then it runs **🏗️ Init ➜ 📋 Plan ➜ 🚀 Apply ➜ 📊 Show outputs**.

### 🤔 Why plan again?

Each job runs on a fresh machine, so CD doesn't have CI's plan file. You *could* upload it as an artifact, but **plan files contain every value in plain text - including the VM password** - and on a public repo, anyone can download artifacts. 😬 So CD makes its own plan from the same commit and applies that.

`terraform apply tfplan` applies a **saved plan**: it doesn't re-plan and doesn't ask "are you sure?". The human approval already happened at the gate.

---

## 7️⃣ 💣 What a destroy run looks like

1. 👆 **Run workflow** with 💣 ticked.
2. 🔍 CI runs **Plan destroy** - the summary shows `N to destroy`.
3. ⏸️ You approve - deletions need approval too.
4. 🚀 CD runs **Plan destroy** then **Apply**. Everything is gone. 🧹

---

## 🧠 Terraform ideas you'll meet

| Idea | In one line |
| --- | --- |
| 🗄️ **State** | Terraform's memory of what it built. Stored in Azure and locked during a run, so two runs never write at once |
| 🔁 **Idempotent** | Run the same code twice and the second plan says *no changes* |
| 🕸️ **Dependencies** | Write `azurerm_subnet.vm.id` and Terraform knows to build the subnet first |
| 🔒 **Lock file** | `.terraform.lock.hcl` pins exact provider versions - commit it |

---

## 🏆 Challenges

### 🥉 Bronze

- 👀 Open a PR that changes `vm_size`. Read the plan - is it `~` or `-/+`?
- 🛑 **Reject** a deployment and check nothing changed in Azure.
- 👥 Require **two** reviewers, or add a 5-minute wait timer, in **Settings ➜ Environments ➜ production**.

### 🥈 Silver

- 💬 Post the plan as a PR comment with `actions/github-script` (the job needs `pull-requests: write`).
- 🛡️ Add a security scan with [Checkov](https://www.checkov.io/) after **🧹 Lint**.
- ⏰ Add an `on: schedule` trigger that plans nightly to spot **drift** - changes made outside Terraform.
- 🧪 Write a [`terraform test`](https://developer.hashicorp.com/terraform/language/tests) that checks the VM has no public IP.

### 🥇 Gold

- 🪪 **Least privilege:** give pull requests their own *read-only* identity (Reader role), so a PR can never change Azure, even by accident.
- 📌 **Pin actions to commit SHAs** instead of tags like `@v7`, so a compromised action can't sneak in. Dependabot will still keep them up to date.
- 🔏 **Prove you applied what you approved:** save a fingerprint of the CI plan (`terraform show -json` ➜ `sha256sum`) as a job output, and make CD stop if its plan is different.
- 🌍 **Add a `test` environment** with its own state file, identity and approval, and deploy to it before `production`.

---

## 📚 Further reading

- [HashiCorp - Terraform style guide](https://developer.hashicorp.com/terraform/language/style)
- [HashiCorp - azurerm backend](https://developer.hashicorp.com/terraform/language/backend/azurerm)
- [HashiCorp - Running Terraform in automation](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)
- [Microsoft - Deploy to Azure with IaC and GitHub Actions](https://learn.microsoft.com/devops/deliver/iac-github-actions)
- [Microsoft - Connect GitHub Actions to Azure with OIDC](https://learn.microsoft.com/azure/developer/github/connect-from-azure-openid-connect)
- [GitHub - Using environments for deployment](https://docs.github.com/actions/deployment/targeting-different-environments/using-environments-for-deployment)
