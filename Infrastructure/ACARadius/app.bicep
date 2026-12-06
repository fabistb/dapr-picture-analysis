extension radius
extension radiusDapr
extension daprPicture

@description('Radius environment resource id')
param environment string

@description('Output storageAccountName of infrastructure.bicep')
param storageAccountName string

@description('Output serviceBusNamespaceName of infrastructure.bicep')
param serviceBusNamespaceName string

@description('Output keyVaultName of infrastructure.bicep')
param keyVaultName string

@description('Output cognitiveServiceEndpoint of infrastructure.bicep')
param cognitiveServiceEndpoint string

resource application 'Radius.Core/applications@2025-08-01-preview' = {
  name: 'dapr-picture-analysis'
  properties: {
    environment: environment
  }
}

resource fileEntryContainer 'DaprPicture.Dapr/blobBindings@2025-08-01-preview' = {
  name: 'file-entry-storage-binding'
  properties: {
    environment: environment
    application: application.id
    storageAccountName: storageAccountName
    containerName: 'file-entry'
    // FileService sends the file as Base64 text; store the decoded bytes (same as Azure/DaprComponents/storage.bicep).
    decodeBase64: true
    // Required by the shared schema (Kubernetes); ignored by the ACA recipe, which uses managed identity.
    accountKeySecret: {
      name: 'unused-on-aca'
      key: 'unused-on-aca'
    }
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
    storageAccountName: storageAccountName
    containerName: 'notification-storage'
    // Required by the shared schema (Kubernetes); ignored by the ACA recipe, which uses managed identity.
    accountKeySecret: {
      name: 'unused-on-aca'
      key: 'unused-on-aca'
    }
    scopes: [
      'notification'
    ]
  }
}

resource daprPubSub 'Radius.Dapr/pubSubBrokers@2025-08-01-preview' = {
  name: 'messagebus'
  properties: {
    environment: environment
    application: application.id
    componentType: 'pubsub.azure.servicebus.topics'
    version: 'v1'
    metadata: {
      namespaceName: {
        value: '${serviceBusNamespaceName}.servicebus.windows.net'
      }
    }
    scopes: [
      'gateway'
      'computervision'
      'notification'
    ]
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
        value: keyVaultName
      }
      azureEnvironment: {
        value: 'AZUREPUBLICCLOUD'
      }
    }
    scopes: [
      'gateway'
      'file-service'
      'computervision'
      'notification'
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
        ports: {
          http: {
            containerPort: 8080
          }
        }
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
        ports: {
          http: {
            containerPort: 8080
          }
        }
        env: {
          COGNITIVE_SERVICE_URL: {
            value: cognitiveServiceEndpoint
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
        ports: {
          http: {
            containerPort: 8080
          }
        }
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
        ports: {
          http: {
            containerPort: 8080
          }
        }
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
