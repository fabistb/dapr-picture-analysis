extension radius

param subscriptionId string = subscription().subscriptionId
param resourceGroupName string = resourceGroup().name

@description('Output containerAppEnvironmentName of infrastructure.bicep')
param containerAppsEnvironmentName string

@description('Output userManagedIdentityId of infrastructure.bicep')
param identityId string

@description('Output userManagedIdentityClientId of infrastructure.bicep')
param identityClientId string

param containerRegistryServer string = 'daprpictureacr001.azurecr.io'

resource recipePack 'Radius.Core/recipePacks@2025-08-01-preview' existing = {
  name: 'dapr-picture-aca'
}

resource bicepSettings 'Radius.Core/bicepSettings@2025-08-01-preview' existing = {
  name: 'dapr-picture-acr'
}

resource env 'Radius.Core/environments@2025-08-01-preview' = {
  name: 'aca'
  properties: {
    bicepSettings: bicepSettings.id
    recipePacks: [
      recipePack.id
    ]
    providers: {
      azure: {
        subscriptionId: subscriptionId
        resourceGroupName: resourceGroupName
      }
    }
    recipeParameters: {
      'Radius.Compute/containers': {
        containerAppsEnvironmentName: containerAppsEnvironmentName
        identityId: identityId
        containerRegistryServer: containerRegistryServer
        externalAppNames: [
          'gateway' // Radius resource name of the gateway container
        ]
      }
      'Radius.Dapr/pubSubBrokers': {
        containerAppsEnvironmentName: containerAppsEnvironmentName
        identityClientId: identityClientId
      }
      'Radius.Dapr/secretStores': {
        containerAppsEnvironmentName: containerAppsEnvironmentName
        identityClientId: identityClientId
      }
      'DaprPicture.Dapr/blobBindings': {
        containerAppsEnvironmentName: containerAppsEnvironmentName
        identityClientId: identityClientId
      }
    }
  }
}
