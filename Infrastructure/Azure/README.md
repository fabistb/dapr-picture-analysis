# Azure
Run the following command to create the necessary azure ressources.

```bash
az deployment group create --name <deployment Name> --resource-group <resource group> --template-file infrastructure.bicep --parameters @parameter.json
```

The caller needs Owner or User Access Administrator (plus Contributor) on the resource group. The template creates role assignments (`Microsoft.Authorization/roleAssignments/write`), so Contributor alone fails with `AuthorizationFailed`. Role assignments can take a few minutes to apply. Until then the `secretstore` component may fail to read Key Vault.

## Dapr Components
Dapr components deploy with `infrastructure.bicep`. Each component is a module in `DaprComponents/`:

| Module | Component | Type |
|---|---|---|
| `storage.bicep` | `file-entry-storage-binding` | `bindings.azure.blobstorage` |
| `notificationstorage.bicep` | `notification-storage` | `bindings.azure.blobstorage` |
| `messagebus.bicep` | `messagebus` | `pubsub.azure.servicebus.topics` |
| `secretstore.bicep` | `secretstore` | `secretstores.azure.keyvault` |
| `statestore.bicep` | `statestore` | `state.azure.cosmosdb` |

Components authenticate with the user-assigned managed identity (`azureClientId`); its roles are assigned by the modules in `RoleAssignments/` (`storage.bicep`, `servicebus.bicep`, `cosmosdb.bicep`, `keyvault.bicep` for Key Vault Secrets User). The Dapr components store no keys or component secrets.

No key is stored in Key Vault. The Computervision services authenticate to Cognitive Services with the managed identity (role _Cognitive Services User_, `RoleAssignments/cognitiveservices.bicep`). Set `AZURE_CLIENT_ID` on the computervision container app to the identity's client id (`userManagedIdentityClientId` output).

### One-time cleanup of existing environments
Earlier deployments stored the Cognitive Services key as `cognitive-service-key` and the storage account key as `storage-connectionString` in Key Vault. Bicep does not delete them on redeploy. After deploying this template, delete and purge both secrets and regenerate the account keys:

```bash
az keyvault secret delete --vault-name <key vault> --name cognitive-service-key
# only needed if soft delete is active on the vault
az keyvault secret purge --vault-name <key vault> --name cognitive-service-key
az keyvault secret delete --vault-name <key vault> --name storage-connectionString
az keyvault secret purge --vault-name <key vault> --name storage-connectionString
az cognitiveservices account keys regenerate --resource-group <resource group> --name <cognitive services account> --key-name key1
az cognitiveservices account keys regenerate --resource-group <resource group> --name <cognitive services account> --key-name key2
az storage account keys renew --resource-group <resource group> --account-name <storage account> --key primary
az storage account keys renew --resource-group <resource group> --account-name <storage account> --key secondary
```

The Cosmos DB account, database (`daprstate`) and container (`statestore`, partition key `/partitionKey`) are created in `infrastructure.bicep`. The state store module gets the endpoint from the account.

No `az containerapp env dapr-component set` needed anymore.
