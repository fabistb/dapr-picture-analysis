// Import the set of Radius resources (Radius.*) into Bicep
extension radius
extension radiusDapr
extension daprPicture

@description('Specifies the environment for resources')
param environment string

@description('The azure location.')
param azLocation string = resourceGroup().location

@description('The azure storage account name')
param storageAccountName string

@description('The cognitive service account name')
param cognitiveServiceAccountName string

@description('The azure servicebus namespace name.')
param serviceBusNamespaceName string

@description('The key vault name')
param keyVaultName string

@description('The client ID of the service principal Dapr and the computervision container use to reach Azure')
param azureClientId string

@description('The object ID of the same service principal')
param azureClientObjectId string

@secure()
@description('The client secret of the same service principal')
param azureClientSecret string

resource application 'Radius.Core/applications@2025-08-01-preview' = {
  name: 'dapr-picture-analysis'
  properties: {
    environment: environment
  }
}

resource storageAccount 'Microsoft.Storage/storageAccounts@2026-09-01' = {
  name: storageAccountName
  location: azLocation
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    accessTier: 'Hot'
    supportsHttpsTrafficOnly: true
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
  }
}

resource fileEntryContainer 'DaprPicture.Dapr/blobBindings@2025-08-01-preview' = {
  name: 'file-entry-storage-binding'
  properties: {
    environment: environment
    application: application.id
    storageAccountName: storageAccount.name
    containerName: 'file-entry'
    scopes: [
      'file-service'
    ]
  }
}

resource notificationContainer 'DaprPicture.Dapr/blobBindings@2025-08-01-preview' = {
  name: 'notification-storage'
  properties: {
    environment: environment
    application: application.id
    storageAccountName: storageAccount.name
    containerName: 'notification-storage'
    scopes: [
      'notification'
    ]
  }
}

resource cognitiveService 'Microsoft.CognitiveServices/accounts@2026-09-01' = {
  name: cognitiveServiceAccountName
  location: azLocation
  sku: {
    name: 'F0'
  }
  kind: 'ComputerVision'
  properties: {
    customSubDomainName: cognitiveServiceAccountName
    networkAcls: {
      defaultAction: 'Allow'
    }
    publicNetworkAccess: 'Enabled'
    disableLocalAuth: true
  }
}

resource serviceBusNamespace 'Microsoft.ServiceBus/namespaces@2026-01-01' = {
  name: serviceBusNamespaceName
  location: azLocation
  sku: {
    name: 'Standard'
  }
  properties: {
    disableLocalAuth: true
  }
}

module storageRoleAssignment '../Azure/RoleAssignments/storage.bicep' = {
  name: 'storageRoleAssignment'
  params: {
    storageAccountName: storageAccount.name
    principalId: azureClientObjectId
  }
}

module serviceBusRoleAssignment '../Azure/RoleAssignments/servicebus.bicep' = {
  name: 'serviceBusRoleAssignment'
  params: {
    serviceBusNamespaceName: serviceBusNamespace.name
    principalId: azureClientObjectId
  }
}

module cognitiveServiceRoleAssignment '../Azure/RoleAssignments/cognitiveservices.bicep' = {
  name: 'cognitiveServiceRoleAssignment'
  params: {
    cognitiveServiceAccountName: cognitiveService.name
    principalId: azureClientObjectId
  }
}

// Becomes a Kubernetes secret of the same name; Dapr resolves secretKeyRef from it through its default Kubernetes secret store.
resource daprCredentials 'Radius.Security/secrets@2025-08-01-preview' = {
  name: 'dapr-credentials'
  properties: {
    environment: environment
    application: application.id
    data: {
      azureClientSecret: {
        value: azureClientSecret
      }
    }
  }
}

resource daprPubSub 'Radius.Dapr/pubSubBrokers@2025-08-01-preview' = {
  name: 'messagebus'
  properties: {
    environment: environment
    application: application.id
    componentType: 'pubsub.azure.servicebus.queues'
    version: 'v1'
    metadata: {
      namespaceName: {
        value: '${serviceBusNamespace.name}.servicebus.windows.net'
      }
      azureTenantId: {
        value: subscription().tenantId
      }
      azureClientId: {
        value: azureClientId
      }
      azureClientSecret: {
        secretKeyRef: {
          name: daprCredentials.name
          key: 'azureClientSecret'
        }
      }
    }
    scopes: [
      'gateway'
      'computervision'
      'notification'
    ]
  }
}

resource keyVault 'Microsoft.KeyVault/vaults@2026-05-15' = {
  name: keyVaultName
  location: azLocation
  properties: {
    sku: {
      name: 'standard'
      family: 'A'
    }
    tenantId: subscription().tenantId
    enableSoftDelete: false
    publicNetworkAccess: 'Enabled'
    enableRbacAuthorization: true
  }
}

// Key Vault Secrets User
var keyVaultSecretsUser = '4633458b-17de-408a-b874-0445c86b69e6'

resource keyVaultRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: keyVault
  name: guid(keyVault.id, azureClientObjectId, keyVaultSecretsUser)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUser)
    principalId: azureClientObjectId
    principalType: 'ServicePrincipal'
  }
}

resource secretStore 'Radius.Dapr/secretStores@2025-08-01-preview' = {
  name: 'secretstore'
  properties: {
    environment: environment
    application: application.id
    componentType: 'secretstores.azure.keyvault'
    version: 'v1'
    metadata: {
      vaultName: {
        value: keyVault.name
      }
      azureTenantId: {
        value: subscription().tenantId
      }
      azureClientId: {
        value: azureClientId
      }
      azureClientSecret: {
        secretKeyRef: {
          name: daprCredentials.name
          key: 'azureClientSecret'
        }
      }
    }
    scopes: [
      'computervision'
    ]
  }
}

resource gateway 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'gateway'
  properties: {
    environment: environment
    application: application.id
    containers: {
      gateway: {
        image: 'daprpictureacr001.azurecr.io/gateway:latest'
      }
    }
    extensions: {
      daprSidecar: {
        appId: 'gateway'
        appPort: 8080
      }
    }
  }
}

resource computervision 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'computervision'
  properties: {
    environment: environment
    application: application.id
    containers: {
      computervision: {
        image: 'daprpictureacr001.azurecr.io/computervision:latest'
        env: {
          COGNITIVE_SERVICE_URL: {
            value: cognitiveService.properties.endpoint
          }
          AZURE_TENANT_ID: {
            value: subscription().tenantId
          }
          AZURE_CLIENT_ID: {
            value: azureClientId
          }
          AZURE_CLIENT_SECRET: {
            valueFrom: {
              secretKeyRef: {
                secretName: daprCredentials.name
                key: 'azureClientSecret'
              }
            }
          }
        }
      }
    }
    extensions: {
      daprSidecar: {
        appId: 'computervision'
        appPort: 8080
      }
    }
  }
}

resource fileService 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'file-service'
  properties: {
    environment: environment
    application: application.id
    containers: {
      fileService: {
        image: 'daprpictureacr001.azurecr.io/fileservice:latest'
      }
    }
    extensions: {
      daprSidecar: {
        appId: 'file-service'
        appPort: 8080
      }
    }
  }
}

resource notification 'Radius.Compute/containers@2025-08-01-preview' = {
  name: 'notification'
  properties: {
    environment: environment
    application: application.id
    containers: {
      notification: {
        image: 'daprpictureacr001.azurecr.io/notificationdotnet:latest'
      }
    }
    extensions: {
      daprSidecar: {
        appId: 'notification'
        appPort: 8080
      }
    }
  }
}
