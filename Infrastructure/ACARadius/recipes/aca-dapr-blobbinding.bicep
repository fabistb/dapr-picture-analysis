// ACA Dapr recipe for DaprPicture.Dapr/blobBindings (bindings.azure.blobstorage).
// Storage account and container must already exist; this only creates the daprComponents entry.
// Uses managed identity (accountName, containerName, azureClientId). accountKeySecret is required by the
// shared schema (Kubernetes) but ignored here: secretKeyRef is not supported on ACA.
@description('Radius-provided object containing information about the resource calling the Recipe')
param context object

@description('Name of the existing Azure Container Apps environment')
param containerAppsEnvironmentName string

@description('Client ID of the user-assigned managed identity Dapr uses to reach the storage account')
param identityClientId string

resource env 'Microsoft.App/managedEnvironments@2026-07-01' existing = {
  name: containerAppsEnvironmentName
}

resource component 'Microsoft.App/managedEnvironments/daprComponents@2026-07-01' = {
  parent: env
  name: context.resource.name
  properties: {
    componentType: 'bindings.azure.blobstorage'
    version: 'v1'
    metadata: [
      { name: 'accountName', value: context.resource.properties.storageAccountName }
      { name: 'containerName', value: context.resource.properties.containerName }
      { name: 'azureClientId', value: identityClientId }
      { name: 'decodeBase64', value: string(context.resource.properties.?decodeBase64 ?? false) }
    ]
    scopes: context.resource.properties.?scopes ?? []
  }
}

output result object = {
  resources: [component.id]
  values: {
    componentName: context.resource.name
  }
}
