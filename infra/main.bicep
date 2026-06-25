@description('Deployment location for all resources.')
param location string = resourceGroup().location

@description('Name of the Azure Container App.')
param appName string = 'octofinance-app'

@description('Name of the Azure Container Apps managed environment.')
param managedEnvironmentName string = 'octofinance-env'

@description('Container image to deploy (for example ghcr.io/org/octofinance:latest).')
param containerImage string

@description('Container target port exposed through ingress.')
param targetPort int = 8000

@description('CPU cores assigned to the container.')
param containerCpu string = '0.5'

@description('Memory assigned to the container.')
param containerMemory string = '1Gi'

@description('Storage account name for Azure Files backing /app/data.')
param storageAccountName string = 'st${uniqueString(resourceGroup().id)}'

@description('Azure Files share name mounted into the container.')
param fileShareName string = 'appdata'

@description('Logical storage binding name inside the Container Apps environment.')
param environmentStorageName string = 'appdata'

@description('Maximum share size in GiB.')
param fileShareQuotaGiB int = 100

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageAccountName
  location: location
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    supportsHttpsTrafficOnly: true
  }
}

resource fileService 'Microsoft.Storage/storageAccounts/fileServices@2023-05-01' = {
  name: 'default'
  parent: storageAccount
}

resource fileShare 'Microsoft.Storage/storageAccounts/fileServices/shares@2023-05-01' = {
  name: fileShareName
  parent: fileService
  properties: {
    enabledProtocols: 'SMB'
    accessTier: 'TransactionOptimized'
    shareQuota: fileShareQuotaGiB
  }
}

resource managedEnvironment 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: managedEnvironmentName
  location: location
  properties: {}
}

resource environmentStorage 'Microsoft.App/managedEnvironments/storages@2024-03-01' = {
  name: environmentStorageName
  parent: managedEnvironment
  properties: {
    azureFile: {
      accountName: storageAccount.name
      accountKey: storageAccount.listKeys().keys[0].value
      shareName: fileShareName
      accessMode: 'ReadWrite'
    }
  }
  dependsOn: [
    fileShare
  ]
}

resource containerApp 'Microsoft.App/containerApps@2024-03-01' = {
  name: appName
  location: location
  properties: {
    managedEnvironmentId: managedEnvironment.id
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: true
        targetPort: targetPort
        transport: 'auto'
      }
    }
    template: {
      containers: [
        {
          name: 'octofinance'
          image: containerImage
          resources: {
            cpu: json(containerCpu)
            memory: containerMemory
          }
          volumeMounts: [
            {
              volumeName: environmentStorageName
              mountPath: '/app/data'
            }
          ]
        }
      ]
      volumes: [
        {
          name: environmentStorageName
          storageType: 'AzureFile'
          storageName: environmentStorageName
        }
      ]
      scale: {
        minReplicas: 1
        maxReplicas: 1
      }
    }
  }
  dependsOn: [
    environmentStorage
  ]
}

output containerAppName string = containerApp.name
output containerAppFqdn string = containerApp.properties.configuration.ingress.fqdn
output containerAppUrl string = 'https://${containerApp.properties.configuration.ingress.fqdn}'
output managedEnvironmentId string = managedEnvironment.id
output storageAccountResourceId string = storageAccount.id
output fileShareResourceId string = fileShare.id
