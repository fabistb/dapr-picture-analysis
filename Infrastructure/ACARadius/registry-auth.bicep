extension radius

// Lets Radius pull the ACA recipes from the private ACR (no anonymous pull).
// Deploy into the Kubernetes environment: Radius.Security/secrets is backed by the default (Kubernetes) recipe pack.

@description('The Radius Environment ID. Injected automatically by the rad CLI.')
param environment string

param registryServer string = 'daprpictureacr001.azurecr.io'

@description('ACR token name (read-only scope map on the recipe repositories)')
param username string

@secure()
@description('ACR token password')
param password string

resource registrySecret 'Radius.Security/secrets@2025-08-01-preview' = {
  name: 'acr-recipes-credentials'
  properties: {
    environment: environment
    data: {
      username: {
        value: username
      }
      password: {
        value: password
      }
    }
  }
}

resource bicepSettings 'Radius.Core/bicepSettings@2025-08-01-preview' = {
  name: 'dapr-picture-acr'
  properties: {
    registryAuthentications: {
      '${registryServer}': {
        authenticationMethod: 'BasicAuth'
        basicAuthSecretId: registrySecret.id
      }
    }
  }
}
