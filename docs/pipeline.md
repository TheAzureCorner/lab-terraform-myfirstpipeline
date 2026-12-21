# Pipeline Deep Dive

This guide walks through [.github/workflows/deploy.yml](../.github/workflows/deploy.yml) block by block. Open the two side by side.

---

## The big picture

| | CI - continuous integration | CD - continuous delivery |
| --- | --- | --- |
| **Job** | `plan` - *CI - validate and plan* | `apply` - *CD - apply to production* |
| **Runs on** | Every pull request, every push to `main`, manual runs | `main` only, when the plan has changes, after approval |
| **Azure identity** | `plan` - **Reader** | `apply` - **Contributor** |
| **Can change Azure?** | No | Yes |
| **Purpose** | Prove the change is valid and show exactly what it will do | Make the approved change |

How a merge to `main` flows through GitHub and Azure:

```mermaid
sequenceDiagram
    autonumber
    actor You
    participant GH as GitHub Actions
    participant Entra as Microsoft Entra ID
    participant State as State storage
    participant Azure

    You->>GH: Merge pull request
    Note over GH: CI job
    GH->>Entra: OIDC token (subject ...:ref:refs/heads/main)
    Entra-->>GH: Access token for the plan identity
    GH->>State: Lock and read state
    GH->>Azure: Read current resources
    GH-->>You: Plan in the job summary
    You->>GH: Approve the production deployment
    Note over GH: CD job
    GH->>Entra: OIDC token (subject ...:environment:production)
    Entra-->>GH: Access token for the apply identity
    GH->>Azure: Create / update / delete
    GH->>State: Write new state and unlock
```

No password or client secret for Azure exists anywhere. GitHub issues a short-lived signed token describing *where* the job is running; Entra ID only swaps it for an Azure token if it matches a federated credential you created in [setup.md](setup.md#step-5---trust-github-federated-credentials).

---

## 1. Name and triggers

```yaml
name: Terraform CI/CD

on:
  pull_request:
    branches: [main]
    paths:
      - "terraform/**"
      - ".github/workflows/deploy.yml"
  push:
    branches: [main]
    paths: # same list
  workflow_dispatch:
    inputs:
      destroy:
        description: "Destroy every resource in this configuration"
        type: boolean
        default: false
```

| Trigger | When | What happens |
| --- | --- | --- |
| `pull_request` | A PR targets `main` | CI only. Shows the plan for review. |
| `push` | A commit lands on `main` (normally a merge) | CI, then CD after approval. |
| `workflow_dispatch` | You click **Run workflow** | Same as a push. Tick **destroy** to tear everything down. |

`paths` means only changes to the [terraform/](../terraform) folder or the workflow itself start a run - editing the docs does not. `type: boolean` turns the input into a checkbox, so nobody has to type `true` correctly.

---

## 2. Permissions

```yaml
permissions: {}
```

Every workflow gets a `GITHUB_TOKEN`. Setting `permissions: {}` at the top removes all of its rights; each job then asks for only what it needs:

```yaml
    permissions:
      contents: read   # check out the code
      id-token: write  # request an OIDC token to sign in to Azure
```

This is GitHub's recommended [least-privilege](https://docs.github.com/actions/security-for-github-actions/security-guides/automatic-token-authentication#modifying-the-permissions-for-the-github_token) setup. `id-token: write` does **not** let the job write to your repo - it only allows it to request a sign-in token.

---

## 3. Shared settings

```yaml
env:
  TF_VERSION: "1.17.3"
  TFLINT_VERSION: "v0.66.0"
  TF_IN_AUTOMATION: "true"
  TF_INPUT: "false"
  ARM_USE_OIDC: "true"
  ARM_TENANT_ID: ${{ vars.AZURE_TENANT_ID }}
  ARM_SUBSCRIPTION_ID: ${{ vars.AZURE_SUBSCRIPTION_ID }}
  TF_VAR_admin_password: ${{ secrets.ADMIN_PASSWORD }}
  DESTROY: ${{ inputs.destroy == true }}
  PLAN_FILTER: "[.resource_changes[]? | {address, actions: .change.actions}]"

defaults:
  run:
    shell: bash
    working-directory: terraform
```

| Setting | Meaning |
| --- | --- |
| `TF_VERSION`, `TFLINT_VERSION` | Exact tool versions, so every run behaves the same. Bump them deliberately. |
| `TF_IN_AUTOMATION` | Tells Terraform it is in a pipeline, so it skips "now run terraform apply" hints. |
| `TF_INPUT=false` | Terraform fails instead of hanging if it would prompt for input. |
| `ARM_USE_OIDC` | The azurerm provider **and** backend sign in with the GitHub OIDC token. |
| `ARM_TENANT_ID`, `ARM_SUBSCRIPTION_ID` | Which tenant and subscription to use. `ARM_CLIENT_ID` (which identity) is set per job. |
| `TF_VAR_admin_password` | Terraform maps any `TF_VAR_<name>` variable to `var.<name>`. The secret never appears on a command line and GitHub masks it in logs. |
| `DESTROY` | `"true"` only when a manual run ticks the checkbox. |
| `PLAN_FILTER` | A `jq` filter that summarises a plan as "which resources, which actions". Used to compare CI and CD plans. |
| `shell: bash` | Runs every script with `-e -o pipefail`, so any failed command fails the step. |
| `working-directory: terraform` | Every `run` step starts inside the [terraform/](../terraform) folder, so commands stay short. |

> IDs are stored as **variables** and only the VM password as a **secret** - see [setup step 8a](setup.md#8a---repository-variables) for why.

---

## 4. The CI job - validate and plan

```yaml
  plan:
    name: CI - validate and plan
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write
    env:
      ARM_CLIENT_ID: ${{ vars.AZURE_PLAN_CLIENT_ID }}
    outputs:
      has_changes: ${{ steps.plan.outputs.has_changes }}
      fingerprint: ${{ steps.plan.outputs.fingerprint }}
```

- `ARM_CLIENT_ID` selects the **read-only** identity. Even if a pull request contained something malicious, it could not change Azure.
- `outputs` pass two values to the CD job: whether there is anything to apply, and a fingerprint of the plan that was reviewed.

### Steps

| Step | Command | Why |
| --- | --- | --- |
| Checkout | `actions/checkout` | Gets the code. `persist-credentials: false` stops the Git token lingering on disk. |
| Set up Terraform | `hashicorp/setup-terraform` | Installs the pinned version. `terraform_wrapper: false` gives raw exit codes, which the Plan step relies on. |
| Set up TFLint | `terraform-linters/setup-tflint` | Installs the linter. |
| Check formatting | `terraform fmt -check -recursive -diff` | Fails if code is not in canonical style and shows the diff. Fix locally with `terraform fmt -recursive`. |
| Initialise | `terraform init` | Downloads the provider (verified against [.terraform.lock.hcl](../terraform/.terraform.lock.hcl)) and connects to remote state. |
| Validate | `terraform validate` | Checks syntax, references and types. |
| Lint | `tflint --init` then `tflint` | Catches things `validate` cannot, such as retired VM sizes or unused variables. Rules are in [.tflint.hcl](../terraform/.tflint.hcl). |
| Plan | `terraform plan ...` | Works out what would change. Explained below. |
| Publish plan | `terraform show -no-color tfplan` | Writes the plan to the job **Summary** page so reviewers do not need to dig through logs. Sensitive values show as `(sensitive value)`. |

> **Why pin actions to a commit SHA?** A tag like `v4` can be moved to different code. A full SHA cannot, which protects you from a compromised action. The `# v4.0.1` comment keeps it readable, and [Dependabot](../.github/dependabot.yml) opens PRs when new versions ship.

### The Plan step

```bash
args=(-lock-timeout=5m -detailed-exitcode -out=tfplan)
if [ "$DESTROY" = "true" ]; then args+=(-destroy); fi

exitcode=0
terraform plan "${args[@]}" || exitcode=$?
if [ "$exitcode" -eq 1 ]; then exit 1; fi

if [ "$exitcode" -eq 2 ]; then has_changes=true; else has_changes=false; fi
echo "has_changes=$has_changes" >> "$GITHUB_OUTPUT"
echo "fingerprint=$(terraform show -json tfplan | jq -c "$PLAN_FILTER" | sha256sum | cut -d' ' -f1)" >> "$GITHUB_OUTPUT"
```

| Flag | Meaning |
| --- | --- |
| `-lock-timeout=5m` | If another run holds the state lock, wait up to 5 minutes instead of failing immediately. |
| `-detailed-exitcode` | Exit `0` = no changes, `1` = error, `2` = changes to apply. |
| `-out=tfplan` | Saves the plan so the summary and fingerprint describe *exactly* this plan. The file stays on the runner and is discarded. |
| `-destroy` | Plans to delete everything. Added only on a destroy run. |

The fingerprint is a SHA-256 of the list of resource addresses and actions (for example `azurerm_bastion_host.main: create`). It contains no values, so it is safe to pass between jobs.

---

## 5. The approval gate

```yaml
    environment:
      name: production
```

This one line on the CD job is the gate. Because the `production` environment has **required reviewers**, GitHub pauses before the job starts and shows **Review deployments**. Nothing runs, and no Azure token is issued, until someone approves.

It also does two more things:

- **Unlocks the deploy identity.** The `apply` identity only trusts tokens with the subject `repo:<owner>/<repo>:environment:production`. A job without this environment cannot use it, even if it knows the client ID.
- **Records an audit trail.** **Settings → Environments → production** and the repo's **Deployments** page show who approved what, and when.

Approving:

1. Open the run in the **Actions** tab. The CD job shows **Waiting for review**.
2. Read the plan on the CI job's **Summary** page.
3. **Review deployments** → tick `production` → add a comment → **Approve and deploy** (or **Reject**).

> **Try it:** require two reviewers, or add a wait timer, under **Settings → Environments → production**.

---

## 6. The CD job - apply

```yaml
  apply:
    name: CD - apply to production
    needs: plan
    if: >-
      github.ref == 'refs/heads/main' &&
      github.event_name != 'pull_request' &&
      needs.plan.outputs.has_changes == 'true'
    environment:
      name: production
      url: ${{ steps.outputs.outputs.portal_url }}
    concurrency:
      group: terraform-production
      cancel-in-progress: false
    env:
      ARM_CLIENT_ID: ${{ vars.AZURE_APPLY_CLIENT_ID }}
      APPROVED_FINGERPRINT: ${{ needs.plan.outputs.fingerprint }}
```

| Setting | Why |
| --- | --- |
| `needs: plan` | CD only starts if CI succeeded. |
| `if:` | Never on pull requests, only on `main`, and only if there is something to change. |
| `environment.url` | After deploying, the run shows a link straight to your resource group. |
| `concurrency` | Only one deployment at a time. A running apply is never cancelled - that could corrupt state. |
| `ARM_CLIENT_ID` | Switches to the **Contributor** identity. |

### Re-plan and compare

```bash
args=(-lock-timeout=5m -out=tfplan)
if [ "$DESTROY" = "true" ]; then args+=(-destroy); fi
terraform plan "${args[@]}"

fingerprint=$(terraform show -json tfplan | jq -c "$PLAN_FILTER" | sha256sum | cut -d' ' -f1)
if [ "$fingerprint" != "$APPROVED_FINGERPRINT" ]; then
  echo "::error::The plan changed after it was approved. Re-run the workflow and review the new plan."
  exit 1
fi
```

The CD job runs on a fresh runner, so it does not have the CI job's plan file. The common fix is to upload the plan as an artifact, but **a plan file contains every input value in plain text - including the VM password** - and artifacts can be downloaded by anyone with read access to the repo (anyone at all, on a public repo).

So instead CD makes its own plan and checks it matches the one you approved. If someone changed something in Azure while the run was waiting, the fingerprints differ and the job stops before touching anything. **You always apply exactly what you reviewed.**

### Apply

```bash
terraform apply tfplan
```

Applying a **saved plan** never prompts and never re-plans, so `-auto-approve` is not needed. The human approval already happened at the environment gate.

### Publish outputs

Skipped on destroy runs. Writes `terraform output` to the job summary and passes `resource_group_portal_url` to the environment link.

---

## 7. What a destroy run looks like

1. Manual run with **destroy** ticked → `DESTROY=true`.
2. CI plans with `-destroy` and shows `N to destroy`.
3. You approve the `production` deployment - deletions need approval too.
4. CD re-plans with `-destroy`, confirms the fingerprint, and applies.

---

## 8. Terraform ideas you will meet

| Idea | In one line |
| --- | --- |
| **State** | Terraform's record of what it manages. Stored remotely and locked during runs so two pipelines never write at once. |
| **Plan** | The difference between your code and reality: `+` create, `~` update in place, `-/+` replace, `-` destroy. |
| **Idempotency** | Run the same code twice and the second plan shows no changes. |
| **Dependency graph** | Terraform reads references such as `azurerm_subnet.vm.id` and creates resources in the right order automatically. |
| **Lock file** | `.terraform.lock.hcl` pins exact provider versions and checksums. Commit it, like a `package-lock.json`. |

---

## 9. Exercises

1. **Catch drift with the fingerprint check.** Start a run, but before approving, add a tag to the resource group in the portal. Approve and watch CD refuse to apply. Re-run to see the new plan.
2. **Post the plan as a PR comment** with `actions/github-script`. You will need `pull-requests: write` on the CI job.
3. **Add a security scan.** Add a [Checkov](https://www.checkov.io/) step after **Lint**. Fix or justify what it finds.
4. **Detect drift on a schedule.** Add an `on: schedule` trigger that runs CI nightly and fails if `has_changes` is `true`.
5. **Add a second environment.** Create `test`, give it its own state key, identity and federated credential, and deploy to it before `production`.
6. **Write a test.** Use [`terraform test`](https://developer.hashicorp.com/terraform/language/tests) with `command = plan` to assert the VM has no public IP.

---

## Further reading

- [HashiCorp - Terraform style guide](https://developer.hashicorp.com/terraform/language/style)
- [HashiCorp - azurerm backend (OIDC with managed identity)](https://developer.hashicorp.com/terraform/language/backend/azurerm)
- [HashiCorp - Running Terraform in automation](https://developer.hashicorp.com/terraform/tutorials/automation/automate-terraform)
- [Microsoft Learn - Deploy to Azure with IaC and GitHub Actions](https://learn.microsoft.com/devops/deliver/iac-github-actions)
- [Microsoft Learn - Connect GitHub Actions to Azure with OpenID Connect](https://learn.microsoft.com/azure/developer/github/connect-from-azure-openid-connect)
- [GitHub - Security hardening for GitHub Actions](https://docs.github.com/actions/security-for-github-actions/security-guides/security-hardening-for-github-actions)
- [GitHub - Using environments for deployment](https://docs.github.com/actions/deployment/targeting-different-environments/using-environments-for-deployment)
