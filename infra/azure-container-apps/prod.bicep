// Production: everything in rg-<app>-prod except the app's image and traffic, which the release workflow owns
// (otherwise every release would show as drift, and a redeploy could put an old image live).
// Deployed by setup.sh; checked for drift by infra-drift.yml with the release identity, which sees only this group.
targetScope = 'resourceGroup'

@minLength(2)
@maxLength(30)
@description('Short app name: lowercase letters, digits, dashes')
param appName string
param location string = resourceGroup().location
param ghRepo string
param alertEmail string
param budget int = 200
param budgetStartDate string
param logRetentionDays int = 90
@description('Principal IDs of the preview identities (outputs of preview.bicep): they may push and pull images')
param previewGhPrincipalId string
param previewPullPrincipalId string
@description('false only on the very first run, before setup.sh has created the app; the alerts need it to exist')
param appExists bool = true

var roles = {
  contributor: 'b24988ac-6180-42a0-ab88-20f7382dd24c'
  acrPull: '7f951dda-4ed3-4680-a7ca-43fe172d538d'
  acrPush: '8311e382-0749-4cb8-b61a-304f252e45ec'
  acrDelete: 'c2f4ef07-c644-48eb-af81-4b1b4947fb11'
}
// globally unique, letters and digits only; the same name setup.sh has always used
var acrName = take(replace('acr${appName}${take(subscription().subscriptionId, 6)}', '-', ''), 50)

resource acr 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  #disable-next-line BCP334 // always at least 9 characters: 'acr', the app name (2+) and 6 of the subscription id
  name: acrName
  location: location
  sku: { name: 'Standard' }
  properties: { adminUserEnabled: false }
}

resource law 'Microsoft.OperationalInsights/workspaces@2023-09-01' = {
  name: 'log-${appName}'
  location: location
  properties: { sku: { name: 'PerGB2018' }, retentionInDays: logRetentionDays }
}

resource cae 'Microsoft.App/managedEnvironments@2024-03-01' = {
  name: 'cae-${appName}-prod'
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

resource pull 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${appName}-pull-prod'
  location: location
}

resource gh 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-${appName}-gh-release'
  location: location
  resource github 'federatedIdentityCredentials' = {
    name: 'github-production'
    properties: {
      issuer: 'https://token.actions.githubusercontent.com'
      subject: 'repo:${ghRepo}:environment:production'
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

// who may do what on the registry. Role assignment names must be known before the deployment starts, so the
// identities made here are keyed by their resource id and the preview ones by the principal id passed in.
var acrGrants = [
  { key: pull.id, principal: 'pull', role: roles.acrPull }
  { key: gh.id, principal: 'gh', role: roles.acrPush }
  { key: previewPullPrincipalId, principal: previewPullPrincipalId, role: roles.acrPull }
  { key: previewGhPrincipalId, principal: previewGhPrincipalId, role: roles.acrPush }
  { key: previewGhPrincipalId, principal: previewGhPrincipalId, role: roles.acrDelete } // removes a closed PR's images
]
resource acrRoles 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for g in acrGrants: {
  name: guid(acr.id, g.key, g.role)
  scope: acr
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', g.role)
    principalId: g.principal == 'pull' ? pull.properties.principalId : g.principal == 'gh' ? gh.properties.principalId : g.principal
    principalType: 'ServicePrincipal'
  }
}]

resource ag 'Microsoft.Insights/actionGroups@2023-01-01' = {
  name: 'ag-${appName}'
  location: 'global'
  properties: {
    enabled: true
    groupShortName: take(appName, 12)
    emailReceivers: [ { name: 'ops', emailAddress: alertEmail, useCommonAlertSchema: true } ]
  }
}

resource app 'Microsoft.App/containerApps@2024-03-01' existing = if (appExists) {
  name: appName
}

var alerts = [
  {
    name: 'alert-${appName}-5xx'
    description: 'More than 10 server errors in 5 minutes: see docs/runbooks/incident.md'
    metric: 'Requests', threshold: 10, window: 'PT5M', every: 'PT1M'
    dimensions: [ { name: 'statusCodeCategory', operator: 'Include', values: [ '5xx' ] } ]
  }
  {
    name: 'alert-${appName}-restarts'
    description: 'The app keeps restarting: see docs/runbooks/incident.md'
    metric: 'RestartCount', threshold: 3, window: 'PT15M', every: 'PT5M'
    dimensions: []
  }
]
resource metricAlerts 'Microsoft.Insights/metricAlerts@2018-03-01' = [for a in alerts: if (appExists) {
  name: a.name
  location: 'global'
  properties: {
    description: a.description
    severity: 2
    enabled: true
    scopes: [ app.id ]
    evaluationFrequency: a.every
    windowSize: a.window
    criteria: {
      'odata.type': 'Microsoft.Azure.Monitor.SingleResourceMultipleMetricCriteria'
      allOf: [ {
        criterionType: 'StaticThresholdCriterion'
        name: a.metric
        metricName: a.metric
        operator: 'GreaterThan'
        threshold: a.threshold
        timeAggregation: 'Total'
        dimensions: a.dimensions
      } ]
    }
    actions: [ { actionGroupId: ag.id } ]
  }
}]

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

output acrName string = acr.name
output environmentName string = cae.name
output ghClientId string = gh.properties.clientId
output ghPrincipalId string = gh.properties.principalId
output pullIdentityId string = pull.id
