@description('The container registry name')
param acrName string

@description('The resource group of the container registry (Infrastructure/Shared)')
param acrResourceGroupName string

@description('The azure storage account name')
param storageAccountName string

@description('The azure service bus namespace name')
param serviceBusNamespaceName string

@description('The container app environment')
param containerAppEnvironmentName string

@description('The log analytics workspace name')
param logAnalyticsWorkspaceName string

@description('The cognitive service account name')
param cognitiveServiceAccountName string

@description('The key vault name')
param keyVaultName string

@description('The user managed identity name')
param userManagedIdentityName string

@description('The resource location')
param location string = resourceGroup().location

resource userManagedIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  name: userManagedIdentityName
  location: location
}

resource serviceBusNamespace 'Microsoft.ServiceBus/namespaces@2026-01-01' = {
  name: serviceBusNamespaceName
  location: location
  sku: {
    name: 'Standard'
  }
  properties: {
    disableLocalAuth: true
  }
}

resource storageAccount 'Microsoft.Storage/storageAccounts@2026-09-01' = {
  name: storageAccountName
  location: location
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

resource fileEntry 'Microsoft.Storage/storageAccounts/blobServices/containers@2026-09-01' = {
  name: '${storageAccountName}/default/file-entry'
  properties: {
    publicAccess: 'None'
  }
  dependsOn: [
    storageAccount
  ]
}

resource notificationStorage 'Microsoft.Storage/storageAccounts/blobServices/containers@2026-09-01' = {
  name: '${storageAccountName}/default/notification-storage'
  properties: {
    publicAccess: 'None'
  }
  dependsOn: [
    storageAccount
  ]
}

resource logAnalyticsWorkspace 'Microsoft.OperationalInsights/workspaces@2026-03-01' = {
  name: logAnalyticsWorkspaceName
  location: location
  properties: {
    retentionInDays: 30
  }
} 

resource containerAppEnvironment 'Microsoft.App/managedEnvironments@2026-07-01' = {
  name: containerAppEnvironmentName
  location: location
  properties: {
    appLogsConfiguration: {
      destination: 'azure-monitor'
    }
  }
}

resource containerAppEnvironmentDiagnostics 'Microsoft.Insights/diagnosticSettings@2021-05-01-preview' = {
  scope: containerAppEnvironment
  name: 'logs'
  properties: {
    workspaceId: logAnalyticsWorkspace.id
    logs: [
      {
        categoryGroup: 'allLogs'
        enabled: true
      }
    ]
  }
}

resource cognitiveService 'Microsoft.CognitiveServices/accounts@2026-09-01' = {
  name: cognitiveServiceAccountName
  location: location
  sku: {
    name: 'F0'
  }
  kind: 'ComputerVision'
  properties: {
    customSubDomainName: cognitiveServiceAccountName
    disableLocalAuth: true
    networkAcls: {
      defaultAction: 'Allow'
    }
    publicNetworkAccess: 'Enabled'
  }
}

resource keyVault 'Microsoft.KeyVault/vaults@2026-05-15' = {
  name: keyVaultName
  location: location
  properties: {
    sku: {
      name: 'standard'
      family: 'A'
    }
    tenantId: subscription().tenantId
    enableRbacAuthorization: true
    publicNetworkAccess: 'Enabled'
  }
}

module storageRoleAssignment '../Azure/RoleAssignments/storage.bicep' = {
  name: 'storageRoleAssignment'
  params: {
    storageAccountName: storageAccount.name
    principalId: userManagedIdentity.properties.principalId
  }
}

module serviceBusRoleAssignment '../Azure/RoleAssignments/servicebus.bicep' = {
  name: 'serviceBusRoleAssignment'
  params: {
    serviceBusNamespaceName: serviceBusNamespace.name
    principalId: userManagedIdentity.properties.principalId
  }
}

module keyVaultRoleAssignment '../Azure/RoleAssignments/keyvault.bicep' = {
  name: 'keyVaultRoleAssignment'
  params: {
    keyVaultName: keyVault.name
    principalId: userManagedIdentity.properties.principalId
  }
}

module cognitiveServiceRoleAssignment '../Azure/RoleAssignments/cognitiveservices.bicep' = {
  name: 'cognitiveServiceRoleAssignment'
  params: {
    cognitiveServiceAccountName: cognitiveService.name
    principalId: userManagedIdentity.properties.principalId
  }
}

module acrPullRoleAssignment 'acr-pull.bicep' = {
  name: 'acrPullRoleAssignment'
  scope: resourceGroup(acrResourceGroupName)
  params: {
    acrName: acrName
    principalId: userManagedIdentity.properties.principalId
  }
}

output containerAppEnvironmentName string = containerAppEnvironment.name
output userManagedIdentityId string = userManagedIdentity.id
output userManagedIdentityClientId string = userManagedIdentity.properties.clientId
output serviceBusNamespaceName string = serviceBusNamespace.name
output storageAccountName string = storageAccount.name
output keyVaultName string = keyVault.name
output cognitiveServiceEndpoint string = cognitiveService.properties.endpoint
