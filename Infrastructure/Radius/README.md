# Radius
Ensure that the following applications are present.

- [Docker](https://docs.docker.com/desktop/)
- [K3d](https://k3d.io/)
- [Dapr](https://docs.dapr.io/getting-started/install-dapr-cli/)
- [Radius](https://docs.radapp.io/installation/)

## Setup K3d cluster
To setup a new _K3d_ cluster.

```bash
k3d cluster create dapr-picture-analysis
```
Ensure that the newly created cluster is setup as context.

```bash
kubectl config current-context
```

Install _Dapr_ on the cluster.
```bash
dapr init -k
```

Install the _Radius_ CLI in the pinned version.
```bash
curl -fsSL https://raw.githubusercontent.com/radius-project/radius/main/deploy/install.sh | /bin/bash -s -- --version 0.63.0
```

Since 0.63 the Radius Bicep extension comes from `ghcr.io` and needs `"experimentalFeaturesEnabled": { "ociEnabled": true }` in `bicepconfig.json`. `rad init` does not overwrite an existing `bicepconfig.json`, so update it manually. Bicep >= 0.45.6 is bundled with `rad`.

Install _Radius_ on the cluster.
```bash
rad install kubernetes
```

To upgrade an existing installation run `rad upgrade kubernetes`. Only upgrades to the next version are supported, so an installation older than 0.62 (e.g. 0.40) has to be uninstalled (`rad uninstall kubernetes`) and installed again.

## Setup Radius environment
Initialize the _Radius environment_ run:

```bash
rad init
```

Ensure that you don't setup a new app in the folder.

```bash
rad env update default --azure-subscription-id <azure subscription> --azure-resource-group  <azure resource group>
```

```bash
az ad sp create-for-rbac -n DaprPictureAnalysis
```

The same service principal is used by Dapr and the computervision container, because a K3d cluster has no Azure workload identity. Note its `appId` (client ID), `password` (client secret) and look up its object ID:

```bash
az ad sp show --id <appId> --query id -o tsv
```

`app.bicep` grants this service principal RBAC roles, so no keys are needed: _Service Bus Data Owner_ (Service Bus namespace), _Storage Blob Data Contributor_ (storage account), _Cognitive Services User_ (Cognitive Services account) and _Key Vault Secrets User_ (key vault). The Azure credential Radius deploys with needs Owner or User Access Administrator on the resource group to create them. Assignments can take a few minutes to apply, so the first deployment may fail until they do.

```bash
rad credential register azure sp --client-id myClientId  --client-secret myClientSecret  --tenant-id myTenantId
```

```bash
az acr update --name myregistry --anonymous-pull-enabled
```

## Resource types
The Dapr resource types `Radius.Dapr/pubSubBrokers` and `Radius.Dapr/secretStores` come from [resource-types-contrib](https://github.com/radius-project/resource-types-contrib) (commit `9073ec4adf71b7a27b5899f609a5e2eaa9fd4c48`). The custom type `DaprPicture.Dapr/blobBindings` is defined in `types/blobBindings.yaml`; it is shared with `Infrastructure/ACARadius` (optional `decodeBase64`, currently used by the ACA recipe only), so after pulling re-run `rad resource-type create --from-file types/blobBindings.yaml` and regenerate `extensions/dapr-picture.tgz` as described below.

Register the types in _Radius_.

```bash
C=https://raw.githubusercontent.com/radius-project/resource-types-contrib/9073ec4adf71b7a27b5899f609a5e2eaa9fd4c48
mkdir -p /tmp/contrib
curl -fsSL $C/Dapr/pubSubBrokers/pubSubBrokers.yaml -o /tmp/contrib/pubSubBrokers.yaml
curl -fsSL $C/Dapr/secretStores/secretStores.yaml -o /tmp/contrib/secretStores.yaml
rad resource-type create --from-file /tmp/contrib/pubSubBrokers.yaml
rad resource-type create --from-file /tmp/contrib/secretStores.yaml
rad resource-type create --from-file types/blobBindings.yaml
```

After changing a type YAML, re-run `rad resource-type create --from-file ...`, regenerate the extension (`rad bicep publish-extension ...`) and republish the recipe (`rad bicep publish ...`).

The Bicep files import the types through the extensions in `extensions/` (see `bicepconfig.json`). The folder is not committed, so generate it before the first build or deploy, and again when a type changes. Both Dapr types share one namespace, so they are merged into one file first.

```bash
(cat /tmp/contrib/pubSubBrokers.yaml; echo; tail -n +3 /tmp/contrib/secretStores.yaml) > /tmp/contrib/radius-dapr.yaml
mkdir -p extensions
rad bicep publish-extension --from-file /tmp/contrib/radius-dapr.yaml --target extensions/radius-dapr.tgz --force
rad bicep publish-extension --from-file types/blobBindings.yaml --target extensions/dapr-picture.tgz --force
```

## Recipes
Recipes provision the infrastructure behind a resource type. Push them to the Azure Container Registry. `blobstoragecontainerdapr` is in `recipes/`, the Dapr recipes are taken from _resource-types-contrib_.

```bash
az acr login --name daprpictureacr001
curl -fsSL $C/Dapr/pubSubBrokers/recipes/kubernetes/bicep/kubernetes-dapr-pubsubbrokers.bicep -o /tmp/contrib/pubsubbrokers.bicep
curl -fsSL $C/Dapr/secretStores/recipes/kubernetes/bicep/kubernetes-dapr-secretstores.bicep -o /tmp/contrib/secretstores.bicep
rad bicep publish --file /tmp/contrib/pubsubbrokers.bicep --target br:daprpictureacr001.azurecr.io/recipes/pubsubbrokers:0.63.0
rad bicep publish --file /tmp/contrib/secretstores.bicep --target br:daprpictureacr001.azurecr.io/recipes/secretstores:0.63.0
rad bicep publish --file recipes/blobstoragecontainerdapr.bicep --target br:daprpictureacr001.azurecr.io/recipes/blobstoragecontainerdapr:0.63.0
```

Deploy the recipe pack and assign it to the environment. The `default` pack stays assigned, because it provides the recipe for `Radius.Compute/containers`.

```bash
rad deploy recipe-pack.bicep --parameters azureClientId=<appId>
rad env update default --recipe-packs default,dapr-picture
```

## Run Radius application

Radius stores only the client secret in the Kubernetes secret `dapr-credentials`, and the Dapr components reference it with `secretKeyRef`. Service Bus and storage are reached with the service principal through Entra ID, so no connection string or account key is stored.

The client secret is read without echo and handed to `rad deploy` as a single-value JSON file (`-p name=@file`), so it appears neither in the shell history nor in the process list. Only the owner can read the file, and it is deleted afterwards.

```bash
read -rs AZ_CLIENT_SECRET
SECRET_FILE=$(umask 077; mktemp)
trap 'rm -f "$SECRET_FILE"' EXIT INT TERM
printf '%s' "$AZ_CLIENT_SECRET" | python3 -c 'import json, sys; print(json.dumps(sys.stdin.read()))' > "$SECRET_FILE"
unset AZ_CLIENT_SECRET

rad deploy app.bicep --parameters @parameters.json \
  --parameters azureClientId=<appId> \
  --parameters azureClientObjectId=<objectId> \
  --parameters azureClientSecret=@"$SECRET_FILE"

rm -f "$SECRET_FILE"; trap - EXIT INT TERM
```

The trap removes the file even if `rad deploy` fails or the shell is interrupted. `python3` encodes the secret as a JSON string, so quotes, backslashes or control characters in it stay intact.

## Resource types & decisions

| Type | Source | Recipe |
|------|--------|--------|
| `Radius.Core/applications` | built-in | – |
| `Radius.Core/recipePacks` | built-in | – (pack `dapr-picture` in recipe-pack.bicep) |
| `Radius.Compute/containers` | built-in | `default` recipe pack |
| `Radius.Security/secrets` | built-in | `default` recipe pack |
| `Radius.Dapr/pubSubBrokers` | resource-types-contrib (pinned commit) | contrib `kubernetes-dapr-pubsubbrokers.bicep`, published to ACR |
| `Radius.Dapr/secretStores` | resource-types-contrib (pinned commit) | contrib `kubernetes-dapr-secretstores.bicep`, published to ACR |
| `DaprPicture.Dapr/blobBindings` | custom, `types/blobBindings.yaml` | `recipes/blobstoragecontainerdapr.bicep` |

- No legacy `Applications.*` types are used. `rad deploy` warns about them since 0.61 and they will be removed. `rad recipe register` was removed in 0.62, so recipes are assigned through recipe packs. The Radius Dapr docs still show `Applications.Dapr/*` examples, do not copy them.
- `Radius.Dapr/*` is not registered by default and is Alpha, so it is registered manually from resource-types-contrib. The pin stays at `9073ec4…` as long as nothing under `Dapr/` changes upstream (checked: no Dapr changes since).
- `DaprPicture.Dapr/blobBindings` stays custom. Contrib has no Dapr bindings type, and `Radius.Storage/objectStorage` provisions storage but creates no Dapr component.
- Pub/sub uses `pubsub.azure.servicebus.queues`. Each topic has exactly one subscriber (`message-received` goes to computervision, `notification-received` to notification), so queues are sufficient. The Azure Container Apps setup uses topics, so switching here would change behavior.
- The `result.resources` entry in `recipes/blobstoragecontainerdapr.bicep` is a deliberate workaround so Radius tracks and cleans up the Dapr component. Keep it until the deployment engine reports Kubernetes resources itself.
- All credentials reach Dapr via `secretKeyRef` on the `dapr-credentials` secret (`Radius.Security/secrets`), never as plain metadata values.

## Known limitations

- The `Radius.*` resource types are preview (`2025-08-01-preview`) and may change between releases.
- `ociEnabled` is an experimental Bicep feature. The build prints a warning for it, which is expected.
- `BCP081` warnings for newer Azure API versions (Storage, CognitiveServices, KeyVault `@2026-*`) are expected. There are no bundled types for them, but the deployment is not blocked.
- The upgrade from 0.62 to 0.63 was only verified by compiling, not deployed to a k3d cluster. For an existing cluster upgrade the CLI, run `rad upgrade kubernetes` and republish the recipes with the new tag.
