// Generic ACA Dapr component recipe.
// Serves: Radius.Dapr/pubSubBrokers and Radius.Dapr/secretStores (componentType/version/metadata/scopes from the resource).
// The Azure resource (e.g. Service Bus, Key Vault) must already exist; this only creates the managedEnvironments/daprComponents entry.
// Auth is the user-assigned managed identity via `azureClientId`.
// secretKeyRef metadata entries are NOT supported on ACA and are skipped; use `value` only.
@description('Radius-provided object containing information about the resource calling the Recipe')
param context object

@description('Name of the existing Azure Container Apps environment')
param containerAppsEnvironmentName string

@description('Client ID of the user-assigned managed identity Dapr uses to reach the Azure resource')
param identityClientId string

resource env 'Microsoft.App/managedEnvironments@2026-07-01' existing = {
  name: containerAppsEnvironmentName
}

var metadata = context.resource.properties.?metadata ?? {}

resource component 'Microsoft.App/managedEnvironments/daprComponents@2026-07-01' = {
  parent: env
  name: context.resource.name
  properties: {
    componentType: context.resource.properties.componentType
    version: context.resource.properties.?version ?? 'v1'
    metadata: concat(
      map(filter(items(metadata), i => contains(i.value, 'value')), i => { name: i.key, value: i.value.value }),
      [{ name: 'azureClientId', value: identityClientId }]
    )
    scopes: context.resource.properties.?scopes ?? []
  }
}

output result object = {
  resources: [component.id]
  values: {
    componentName: context.resource.name
  }
}
