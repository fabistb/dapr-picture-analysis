# ACARadius

The application runs on _Azure Container Apps_ (ACA), deployed and wired through _Radius_. The Radius control plane runs on the K3d cluster from `Infrastructure/Radius`; only the workloads land in ACA.

## Status
Radius ACA support is not released upstream: [radius-project/radius#13015](https://github.com/radius-project/radius/issues/13015), [#13377](https://github.com/radius-project/radius/issues/13377), design note [PR #13233](https://github.com/radius-project/radius/pull/13233).

The container recipe (`recipes/aca-containers.bicep`) is forked from `willtsai/radius-project-resource-types-contrib`, branch `add-azure-container-apps-recipes`, commit `02f79ecf60004abc507613fa453a6ee64e035176`. That branch is not merged. Local changes:
- user-assigned identity attached to the app (`identityId`)
- ACR pull via that identity (`containerRegistryServer`)
- `ingressExternal` replaced by `externalAppNames`
- memory fix: `memoryInMib` is converted to Gi with decimal math (Bicep integer division gave `0Gi`)

The Dapr recipes (`aca-dapr-component.bicep`, `aca-dapr-blobbinding.bicep`) are our own.

## Architecture
- Same Azure resources as the Azure method (`Infrastructure/Azure`), except the Cosmos DB state store, which no deployed service uses.
- Managed identity everywhere. Dapr components and the computervision container authenticate with the user-assigned identity (`azureClientId`, `identityClientId`); no keys for Service Bus, storage or Cognitive Services. The only secret is the read-only ACR token for recipe pulls (step 3).
- Same Radius control plane as the Radius method, but a separate Radius environment `aca` that uses only the recipe pack `dapr-picture-aca`. It does not use `default`, because `Radius.Security/secrets` is Kubernetes-only.

## Prerequisites
- Radius 0.63 control plane and CLI, as in `Infrastructure/Radius/README.md` (install, `rad credential register azure`).
- `az` CLI, logged in as Owner or User Access Administrator (plus Contributor) on the resource group and on the ACR resource group. `infrastructure.bicep` creates role assignments (`Microsoft.Authorization/roleAssignments/write`), so Contributor alone fails with `AuthorizationFailed`.
- ACR `daprpictureacr001` from `Infrastructure/Shared`, with images pushed.
- No anonymous pull needed. Radius 0.63 authenticates to the private ACR for recipes via `Radius.Core/bicepSettings` (BasicAuth, step 3). Container Apps pull images with the managed identity (AcrPull).
- Radius resource types and generated extensions from `Infrastructure/Radius/README.md` (section _Resource types_). `bicepconfig.json` imports `../Radius/extensions/`.

## Deploy
Run from `Infrastructure/ACARadius`.

1. Create the Azure resources (ACA environment, identity, Service Bus, storage, Key Vault, Cognitive Services, role assignments):

```bash
az deployment group create --name <deployment name> --resource-group <resource group> --template-file infrastructure.bicep --parameters @parameter.json acrResourceGroupName=<resource group of the Shared ACR>
```

`acrResourceGroupName` is required: the AcrPull role assignment is created in the ACR's resource group, which usually differs from the ACA one.

2. Publish the three ACA recipes:

```bash
az acr login --name daprpictureacr001
rad bicep publish --file recipes/aca-containers.bicep --target br:daprpictureacr001.azurecr.io/recipes/aca-containers:0.63.0
rad bicep publish --file recipes/aca-dapr-component.bicep --target br:daprpictureacr001.azurecr.io/recipes/aca-dapr-component:0.63.0
rad bicep publish --file recipes/aca-dapr-blobbinding.bicep --target br:daprpictureacr001.azurecr.io/recipes/aca-dapr-blobbinding:0.63.0
```

3. Registry authentication for the recipes. Create a read-only ACR token scoped to the recipe repositories, then store it as `Radius.Core/bicepSettings` `dapr-picture-acr` (the secret lives in the Kubernetes environment `default`, because `Radius.Security/secrets` needs the Kubernetes recipe):

```bash
SECRET_FILE=$(umask 077; mktemp)
trap 'rm -f "$SECRET_FILE"' EXIT INT TERM
az acr token create --name radius-recipes --registry daprpictureacr001 \
  --repository recipes/aca-containers content/read \
  --repository recipes/aca-dapr-component content/read \
  --repository recipes/aca-dapr-blobbinding content/read \
  --query "credentials.passwords[0].value" -o json > "$SECRET_FILE"
rad deploy registry-auth.bicep --environment default --parameters username=radius-recipes --parameters password=@"$SECRET_FILE"
```

The password goes straight into a `0600` temp file (`-o json` writes it as a JSON string, as `@file` expects) and never appears in argv or shell history.

4. Deploy the recipe pack `dapr-picture-aca`:

```bash
rad deploy recipe-pack.bicep
```

5. Read the outputs of step 1 and deploy the Radius environment `aca`. Pass the values explicitly:

```bash
az deployment group show --resource-group <resource group> --name <deployment name> --query properties.outputs
rad deploy environment.bicep -p subscriptionId=<subscription id> -p resourceGroupName=<resource group> -p containerAppsEnvironmentName=<containerAppEnvironmentName> -p identityId=<userManagedIdentityId> -p identityClientId=<userManagedIdentityClientId>
```

6. Deploy the application into `aca`. Update `parameters.json` with the outputs of step 1 (`storageAccountName`, `serviceBusNamespaceName`, `keyVaultName`, `cognitiveServiceEndpoint`, `identityClientId` = `userManagedIdentityClientId`) first:

```bash
rad deploy app.bicep --environment aca --parameters @parameters.json
```

### Teardown
```bash
rad app delete dapr-picture-analysis
rad env delete aca
az group delete --name <resource group>
```
Teardown is not verified. Only delete the resource group if it holds nothing else. The ACR lives in `Infrastructure/Shared`.
The Key Vault is soft-deleted (mandatory on Azure), so its name stays reserved. To redeploy with the same name, purge it: `az keyvault purge --name <key vault name>`.

## Platform differences: Radius on Kubernetes vs ACARadius

| Topic | Radius (K3d) | ACARadius (ACA) |
|---|---|---|
| Identity | Service principal (`rad credential register azure sp`) for Dapr | User-assigned managed identity, `azureClientId` |
| Secrets | `Radius.Security/secrets` and `secretKeyRef` | None; `secretKeyRef` is not supported on ACA |
| Ingress | Container port per app | `externalAppNames` marks `gateway` as external |
| Dapr components | Kubernetes resources | `Microsoft.App/managedEnvironments/daprComponents` in the ACA environment |
| Pub/sub | `pubsub.azure.servicebus.queues` | `pubsub.azure.servicebus.topics` (as in the Azure method) |
| Recipe pack | `default` plus `dapr-picture` | `dapr-picture-aca` only |
| Environment | `default` on K3d | `aca` with `providers.azure` |

## Limitations and workarounds
- `secretKeyRef` is not supported on ACA. The Dapr recipes use only `value` metadata (managed identity via `azureClientId`, no secrets).
- `decodeBase64` on `blobBindings` is honoured by the ACA recipe only (set for `file-entry-storage-binding`, as in the Azure method). The Kubernetes recipe does not set it yet.
- Ingress: `ingressExternal` is one flag for the whole recipe. `externalAppNames` matches the Radius resource name (`gateway`), so the app name must not change.
- The ACA environment must exist in the resource group named by `providers.azure.resourceGroupName`, because the recipe builds its resource id from the name.
- `memoryInMib` must match an ACA CPU/memory pair. Use the defaults or a valid pair.
- Recipe `values` `fqdn` and `url` are not in the `Radius.Compute/containers` schema. Not verified whether Radius accepts or drops them.
- Two-stage deploy (infrastructure, then Radius). A single-stage deploy is not verified.
- No Cosmos DB state store.
- Recipe registry auth: `bicepSettings` supports only `BasicAuth` in 0.63 (`AzureWI` is planned), so an ACR token is used. Its secret lives in the Kubernetes environment `default`; not verified end-to-end.
- Key Vault uses Azure RBAC (identity: Key Vault Secrets User). Role assignments can take a few minutes to apply.
- The container recipe is an unmerged fork (pinned commit). Not yet deployed or tested end-to-end in Azure.
