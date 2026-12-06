extension radius

// Own pack for the ACA environment; the env references only this pack (not default).
resource acaRecipePack 'Radius.Core/recipePacks@2025-08-01-preview' = {
  name: 'dapr-picture-aca'
  properties: {
    recipes: {
      'Radius.Compute/containers': {
        kind: 'bicep'
        source: 'daprpictureacr001.azurecr.io/recipes/aca-containers:0.63.0'
      }
      'Radius.Dapr/pubSubBrokers': {
        kind: 'bicep'
        source: 'daprpictureacr001.azurecr.io/recipes/aca-dapr-component:0.63.0'
      }
      'Radius.Dapr/secretStores': {
        kind: 'bicep'
        source: 'daprpictureacr001.azurecr.io/recipes/aca-dapr-component:0.63.0'
      }
      'DaprPicture.Dapr/blobBindings': {
        kind: 'bicep'
        source: 'daprpictureacr001.azurecr.io/recipes/aca-dapr-blobbinding:0.63.0'
      }
    }
  }
}
