@description('The cognitive service account name')
param cognitiveServiceAccountName string

resource cognitiveService 'Microsoft.CognitiveServices/accounts@2026-09-01' existing = {
  name: cognitiveServiceAccountName
}

@description('The principal id of the user managed identity')
param principalId string

var cognitiveServicesUser = 'a97b65f3-24c7-4388-baec-2e87135dc908'

resource cognitiveServiceRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: cognitiveService
  name: guid(cognitiveService.id, principalId, cognitiveServicesUser)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', cognitiveServicesUser)
    principalId: principalId
    principalType: 'ServicePrincipal'
  }
}
