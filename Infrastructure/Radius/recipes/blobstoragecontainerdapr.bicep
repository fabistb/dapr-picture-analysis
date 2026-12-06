@description('Radius-provided object containing information about the resource calling the Recipe')
param context object

@description('Tenant ID of the service principal Dapr uses to reach the storage account')
param azureTenantId string

@description('Client ID of the same service principal')
param azureClientId string

var storageAccountName = context.resource.properties.storageAccountName
var containerName = context.resource.properties.containerName
var namespace = context.runtime.kubernetes.namespace

resource storageAccount 'az:Microsoft.Storage/storageAccounts@2026-09-01' existing = {
  name: storageAccountName
}

resource storageContainer 'az:Microsoft.Storage/storageAccounts/blobServices/containers@2026-09-01' = {
  name: '${storageAccount.name}/default/${containerName}'
  properties: {
    publicAccess: 'None'
  }
}

extension kubernetes with {
  kubeConfig: ''
  namespace: namespace
} as kubernetes

var daprType = 'bindings.azure.blobstorage'
var daprVersion = 'v1'

var labels = {
  'radapp.io/resource': context.resource.name
  'radapp.io/application': context.application != null ? context.application.name : ''
  'radapp.io/environment': context.environment != null ? context.environment.name : ''
  'radapp.io/resource-type': replace(context.resource.type, '/', '-')
  'radapp.io/resource-group': split(context.resource.id, '/')[5]
}

#disable-next-line BCP081
resource daprComponent 'dapr.io/Component@v1alpha1' = {
  metadata: {
    name: context.resource.name
    namespace: namespace
    labels: labels
  }
  spec: {
    type: daprType
    version: daprVersion
    metadata: [
      {
        name: 'accountName'
        value: storageAccount.name
      }
      {
        name: 'azureTenantId'
        value: azureTenantId
      }
      {
        name: 'azureClientId'
        value: azureClientId
      }
      {
        name: 'azureClientSecret'
        secretKeyRef: {
          name: 'dapr-credentials'
          key: 'azureClientSecret'
        }
      }
      {
        name: 'containerName'
        value: containerName
      }
    ]
  }
  scopes: context.resource.properties.?scopes ?? []
}

output result object = {
  // This workaround is needed because the deployment engine omits Kubernetes resources from its output.
  // This allows Kubernetes resources to be cleaned up when the resource is deleted.
  // Once this gap is addressed, users won't need to do this.
  resources: [
    '/planes/kubernetes/local/namespaces/${namespace}/providers/dapr.io/Component/${daprComponent.metadata.name}'
  ]
  values: {
    componentName: daprComponent.metadata.name
  }
}
