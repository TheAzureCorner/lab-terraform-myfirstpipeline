# Azure and GitHub Setup

Do this once, before the first pipeline run. It creates everything the pipeline needs **outside** of Terraform:

| What | Why |
| --- | --- |
| Storage account for Terraform state | The plan and apply jobs run on different, short-lived runners. Remote state (with locking) is what they share. |
| Two user-assigned managed identities | `plan` is read-only (used by CI on every PR). `apply` can change resources (used by CD only after approval). |
| Federated credentials (OIDC) | GitHub proves who it is with a short-lived token. **No client secrets are stored anywhere.** |
| GitHub variables, secret and environment | Tell the workflow which identities to use and add the approval gate. |

This follows the [HashiCorp azurerm backend guidance](https://developer.hashicorp.com/terraform/language/backend/azurerm) (Entra ID auth with OIDC and a user-assigned managed identity) and [Microsoft's GitHub Actions OIDC guidance](https://learn.microsoft.com/azure/developer/github/connect-from-azure-openid-connect).

> **Time:** about 15 minutes. **Cost:** pennies per month for the state storage.

---

## Before you start

- An Azure subscription where you are **Owner** (or Contributor + Role Based Access Control Administrator). You need this to create role assignments.
- Your GitHub repository, either **public** or on a plan that supports environment protection rules for private repos (GitHub Pro, Team or Enterprise).
- A terminal. The easiest option is **Azure Cloud Shell (Bash)** at <https://shell.azure.com> - the Azure CLI is already installed and signed in. Every command below is Bash.

---

## Step 1 - Set your variables

Copy this block, change `GITHUB_REPO`, and paste it into Cloud Shell. Every later step uses these values, so keep the same shell open.

```bash
GITHUB_REPO="YourGitHubUser/lab-terraform-myfirstpipeline"  # owner/repo, exactly as it appears in the GitHub URL
LOCATION="uksouth"

STATE_RG="rg-tfstate-myfirstpipeline"
STATE_SA="sttfstate$RANDOM$RANDOM"       # globally unique, 3-24 lowercase letters/numbers
STATE_CONTAINER="tfstate"

PLAN_ID_NAME="id-myfirstpipeline-plan"
APPLY_ID_NAME="id-myfirstpipeline-apply"

SUBSCRIPTION_ID=$(az account show --query id -o tsv)
TENANT_ID=$(az account show --query tenantId -o tsv)

echo "Subscription: $SUBSCRIPTION_ID"
echo "Storage account name (write this down): $STATE_SA"
```

Check the subscription is the one you expect. If not, run `az account set --subscription "<name or id>"` and paste the block again.

---

## Step 2 - Register resource providers

Version 5 of the azurerm provider no longer registers Azure resource providers for you, and the pipeline identities deliberately do not have permission to. Register the ones this lab uses:

```bash
for rp in Microsoft.Storage Microsoft.ManagedIdentity Microsoft.Network Microsoft.Compute; do
  az provider register --namespace "$rp"
done
```

---

## Step 3 - Create the state storage account

```bash
az group create --name "$STATE_RG" --location "$LOCATION"

az storage account create \
  --name "$STATE_SA" \
  --resource-group "$STATE_RG" \
  --location "$LOCATION" \
  --sku Standard_LRS \
  --kind StorageV2 \
  --https-only true \
  --min-tls-version TLS1_2 \
  --allow-blob-public-access false \
  --allow-shared-key-access false

az storage container-rm create \
  --storage-account "$STATE_SA" \
  --resource-group "$STATE_RG" \
  --name "$STATE_CONTAINER"

az storage account blob-service-properties update \
  --account-name "$STATE_SA" \
  --resource-group "$STATE_RG" \
  --enable-versioning true \
  --enable-delete-retention true --delete-retention-days 30 \
  --enable-container-delete-retention true --container-delete-retention-days 30

az lock create --name lock-tfstate --resource-group "$STATE_RG" --lock-type CanNotDelete
```

What the hardening does:

| Setting | Why |
| --- | --- |
| `--allow-shared-key-access false` | Only Microsoft Entra ID can reach the data - no storage keys to leak. |
| `--allow-blob-public-access false`, `--https-only`, TLS 1.2 | State can contain secrets (including the VM password). Keep it private and encrypted in transit. |
| Versioning + soft delete | Roll back a corrupted or deleted state file. |
| `CanNotDelete` lock | Stops someone deleting the state resource group by accident. |

> `container-rm` creates the container through Azure Resource Manager, so it works even though key access is disabled.

---

## Step 4 - Create the pipeline identities

```bash
az identity create --name "$PLAN_ID_NAME"  --resource-group "$STATE_RG" --location "$LOCATION"
az identity create --name "$APPLY_ID_NAME" --resource-group "$STATE_RG" --location "$LOCATION"

PLAN_CLIENT_ID=$(az identity show -n "$PLAN_ID_NAME" -g "$STATE_RG" --query clientId -o tsv)
PLAN_PRINCIPAL_ID=$(az identity show -n "$PLAN_ID_NAME" -g "$STATE_RG" --query principalId -o tsv)
APPLY_CLIENT_ID=$(az identity show -n "$APPLY_ID_NAME" -g "$STATE_RG" --query clientId -o tsv)
APPLY_PRINCIPAL_ID=$(az identity show -n "$APPLY_ID_NAME" -g "$STATE_RG" --query principalId -o tsv)
```

---

## Step 5 - Trust GitHub (federated credentials)

Each credential trusts **one** GitHub context. A token from anywhere else is rejected.

```bash
ISSUER="https://token.actions.githubusercontent.com"
AUDIENCE="api://AzureADTokenExchange"

# plan identity: pull requests and pushes to main
az identity federated-credential create --identity-name "$PLAN_ID_NAME" --resource-group "$STATE_RG" \
  --name github-pull-request --issuer "$ISSUER" --audiences "$AUDIENCE" \
  --subject "repo:${GITHUB_REPO}:pull_request"

az identity federated-credential create --identity-name "$PLAN_ID_NAME" --resource-group "$STATE_RG" \
  --name github-main --issuer "$ISSUER" --audiences "$AUDIENCE" \
  --subject "repo:${GITHUB_REPO}:ref:refs/heads/main"

# apply identity: ONLY the protected production environment
az identity federated-credential create --identity-name "$APPLY_ID_NAME" --resource-group "$STATE_RG" \
  --name github-production --issuer "$ISSUER" --audiences "$AUDIENCE" \
  --subject "repo:${GITHUB_REPO}:environment:production"
```

> The subject is case-sensitive and must match your repository name exactly.

---

## Step 6 - Grant least-privilege access

```bash
SUB_SCOPE="/subscriptions/$SUBSCRIPTION_ID"
STATE_SCOPE="$(az storage account show -n "$STATE_SA" -g "$STATE_RG" --query id -o tsv)/blobServices/default/containers/$STATE_CONTAINER"

# plan: read Azure, read/write state (state locking writes a blob lease)
az role assignment create --assignee-object-id "$PLAN_PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
  --role "Reader" --scope "$SUB_SCOPE"
az role assignment create --assignee-object-id "$PLAN_PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
  --role "Storage Blob Data Contributor" --scope "$STATE_SCOPE"

# apply: create/update/delete resources, read/write state
az role assignment create --assignee-object-id "$APPLY_PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
  --role "Contributor" --scope "$SUB_SCOPE"
az role assignment create --assignee-object-id "$APPLY_PRINCIPAL_ID" --assignee-principal-type ServicePrincipal \
  --role "Storage Blob Data Contributor" --scope "$STATE_SCOPE"
```

Role assignments can take a few minutes to take effect.

> **Least privilege in real projects:** scope `Contributor` to a pre-created resource group instead of the whole subscription. It is subscription-wide here only because Terraform creates the lab's resource group.

---

## Step 7 - Point Terraform at your state

Open [terraform/backend.tf](../terraform/backend.tf) and replace `REPLACE_ME` with the storage account name from Step 1:

```hcl
storage_account_name = "sttfstate1234567890"
```

Commit this change on a branch - you will open your first pull request with it in the readme walkthrough.

---

## Step 8 - Configure GitHub

Print the values you need:

```bash
echo "AZURE_TENANT_ID        = $TENANT_ID"
echo "AZURE_SUBSCRIPTION_ID  = $SUBSCRIPTION_ID"
echo "AZURE_PLAN_CLIENT_ID   = $PLAN_CLIENT_ID"
echo "AZURE_APPLY_CLIENT_ID  = $APPLY_CLIENT_ID"
```

### 8a - Repository variables

**Settings → Secrets and variables → Actions → Variables → New repository variable**. Add all four values above.

These are identifiers, not secrets. Storing them as variables keeps them visible and easy to check; the federated credentials are what stop anyone else using them.

### 8b - Repository secret

**Settings → Secrets and variables → Actions → Secrets → New repository secret**

| Name | Value |
| --- | --- |
| `ADMIN_PASSWORD` | A strong password for the VM: 12-123 characters, at least three of lowercase, uppercase, number, special character. Do not use `admin`/`administrator` patterns. |

Terraform checks these rules at plan time (see [variables.tf](../terraform/variables.tf)), so a weak password fails fast in CI instead of halfway through a deployment.

### 8c - The `production` environment (approval gate)

**Settings → Environments → New environment** → name it `production` (lower case, exactly).

1. Tick **Required reviewers** and add yourself.
2. Leave **Prevent self-review** unticked for this lab, so you can approve your own deployments.
3. Under **Deployment branches and tags**, choose **Selected branches and tags** and add `main`.
4. **Save protection rules**.

> **Prefer the command line?** Cloud Shell includes the GitHub CLI. After `gh auth login`:
>
> ```bash
> gh variable set AZURE_TENANT_ID       --repo "$GITHUB_REPO" --body "$TENANT_ID"
> gh variable set AZURE_SUBSCRIPTION_ID --repo "$GITHUB_REPO" --body "$SUBSCRIPTION_ID"
> gh variable set AZURE_PLAN_CLIENT_ID  --repo "$GITHUB_REPO" --body "$PLAN_CLIENT_ID"
> gh variable set AZURE_APPLY_CLIENT_ID --repo "$GITHUB_REPO" --body "$APPLY_CLIENT_ID"
> gh secret set ADMIN_PASSWORD --repo "$GITHUB_REPO"   # prompts, so the password never lands in shell history
> ```
>
> Create the environment and its reviewers in the browser - it is quicker than the API.

---

## Optional - run Terraform from your own machine

Shared-key access is disabled, so your own account also needs a data role on the state container:

```bash
az role assignment create --assignee "$(az ad signed-in-user show --query id -o tsv)" \
  --role "Storage Blob Data Contributor" --scope "$STATE_SCOPE"
```

Then follow **Run it locally** in the [readme](../readme.md#run-it-locally-optional).

---

## Clean up (when you have finished the lab)

1. Run the pipeline with **destroy** ticked first (see the [readme](../readme.md#6-destroy-everything)), so nothing is left orphaned.
2. Then remove the bootstrap resources:

```bash
az lock delete --name lock-tfstate --resource-group "$STATE_RG"
az group delete --name "$STATE_RG" --yes
```

Deleting the resource group removes the state file, both identities and their federated credentials. Role assignments for deleted identities show as "Unknown" in the portal and can be removed there.

---

## Troubleshooting

| Error | Cause | Fix |
| --- | --- | --- |
| `AADSTS700213: No matching federated identity record found` | The token's subject does not match any federated credential. The error prints the subject GitHub sent. | Compare it with Step 5. Check repo name casing, branch `main`, and environment `production`. |
| `AuthorizationFailed` during plan or apply | Role assignment missing or not yet propagated. | Wait five minutes, then check Step 6. |
| `403 ... This request is not authorized` on `terraform init` | Identity lacks **Storage Blob Data Contributor** on the container. | Re-run the Step 6 storage commands. |
| `KeyBasedAuthenticationNotPermitted` | Something tried to use storage keys. | Make sure `use_azuread_auth = true` is still in [backend.tf](../terraform/backend.tf). |
| `storage account name already exists` | Names are global. | Re-run Step 1 for a new random name. |
| `MissingSubscriptionRegistration` | A resource provider is not registered. | Re-run Step 2. |

---

Setup done. Head back to the [readme](../readme.md#walkthrough) to run your first pipeline.
