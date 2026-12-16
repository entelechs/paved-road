// Previews: everything in rg-<app>-preview. Deployed by setup.sh; checked for drift by infra-drift.yml with the
// preview identity, which can see only this resource group.
targetScope = 'resourceGroup'

@minLength(2)
@maxLength(30)
@description('Short app name: lowercase letters, digits, dashes')
param appName string
param location string = resourceGroup().location
@description('owner/repo of the app on GitHub; only its `preview` environment may log in as the preview identity')
param ghRepo string
param alertEmail string
param budget int = 50
@description('First day of the month the budget started, yyyy-MM-dd; fixed so it does not show as drift')
param budgetStartDate string
param logRetentionDays int = 30

var roles = {
  contributor: 'b24988ac-6180-42a0-ab88-20f7382dd24c'
}

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'log-${appName}-preview'
  location: location
  properties: { sku: { name: 'PerGB2018' }, retentionInDays: logRetentionDays }
}

resource cae 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: 'cae-${appName}-preview'
  location: location
  properties: {
    // the profile `az containerapp env create` has made by default since 2024; declared so the files match it
    workloadProfiles: [ { name: 'Consumption', workloadProfileType: 'Consumption' } ]
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: { customerId: law.properties.customerId, sharedKey: law.listKeys().primarySharedKey }
    }
  }
}

// the preview apps pull their image with this identity (AcrPull is granted in prod.bicep, where the registry is)
resource pull 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${appName}-pull-preview'
  location: location
}

// GitHub Actions in the `preview` environment of this repository, and nothing else, can log in as this identity
resource gh 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${appName}-gh-preview'
  location: location
  resource github 'federatedIdentityCredentials' = {
    name: 'github-preview'
    properties: {
      issuer: 'https://token.actions.githubusercontent.com'
      subject: 'repo:${ghRepo}:environment:preview'
      audiences: [ 'api://AzureADTokenExchange' ]
    }
  }
}

resource ghContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, gh.id, roles.contributor)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roles.contributor)
    principalId: gh.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

resource monthly 'Microsoft.Consumption/budgets@2023-05-01' = {
  name: 'budget-${resourceGroup().name}'
  properties: {
    category: 'Cost'
    amount: budget
    timeGrain: 'Monthly'
    timePeriod: { startDate: budgetStartDate }
    notifications: {
      actual80: { enabled: true, operator: 'GreaterThan', threshold: 80, thresholdType: 'Actual', contactEmails: [ alertEmail ] }
      actual100: { enabled: true, operator: 'GreaterThan', threshold: 100, thresholdType: 'Actual', contactEmails: [ alertEmail ] }
    }
  }
}

output environmentName string = cae.name
output ghClientId string = gh.properties.clientId
output ghPrincipalId string = gh.properties.principalId
output pullIdentityId string = pull.id
output pullPrincipalId string = pull.properties.principalId
