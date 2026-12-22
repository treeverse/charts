# lakeFS Helm Chart

A Helm chart to deploy lakeFS on Kubernetes.

## Installing the Chart

First, add the lakeFS helm repository:

```bash
helm repo add lakefs https://charts.lakefs.io
```

### Quickstart

For learning purposes, you can install lakeFS with the following commands:

```bash
# Deploy lakeFS with helm release "my-lakefs"
helm install my-lakefs lakefs/lakefs
```

This will start lakeFS while data will be stored inside the container and will not be persisted.

### Custom Configuration

To install the chart with custom configuration values:

```bash
# Deploy lakeFS with helm release "my-lakefs"
helm install -f my-values.yaml my-lakefs lakefs/lakefs
```

Example `my-values.yaml` using PostgreSQL:

```yaml
secrets:
  databaseConnectionString: postgres://postgres:myPassword@my-lakefs-db.rds.amazonaws.com:5432/lakefs?search_path=lakefs
  authEncryptSecretKey: <some random string>
lakefsConfig: |
  database:
    type: postgres
  blockstore:
    type: s3
    s3:
      region: us-east-1
  gateways:
    s3:
      domain_name: s3.lakefs.example.com
```

Example `my-values.yaml` using PostgreSQL with Cloud SQL Auth Proxy in GCP:

```yaml
secrets:
    databaseConnectionString: postgres://<DB_USERNAME>:<DB_PASSWORD>@localhost:5432/<DB_NAME>
    authEncryptSecretKey: <some random string>
lakefsConfig: |
  database:
    type: postgres
  blockstore:
    type: gs
    gs:
      credentials_json: '<credentials_json>'
serviceAccount:
  name: <service account name>
gcpFallback:
  enabled: true
  instance: <my_project>:<my_region>:<my_instance>=tcp:5432
```

Example `my-values.yaml` using DynamoDB:
```yaml
secrets:
  authEncryptSecretKey: <some random string>
lakefsConfig: |
  database:
    type: dynamodb
    dynamodb:
      table_name: my-lakefs
      aws_region: us-east-1
  blockstore:
    type: s3
    s3:
      region: us-east-1
  gateways:
    s3:
      domain_name: s3.lakefs.example.com
```

The `lakefsConfig` parameter is the lakeFS configuration documented [here](https://docs.lakefs.io/reference/configuration.html), but without sensitive information.
Sensitive information like `database_connection_string` (used by PostgreSQL) is given through "secrets" section, and will be injected into Kubernetes secrets.

You should give your Kubernetes nodes access to all S3 buckets (or other resources) you intend to use lakeFS with.
If you can't provide such access, lakeFS can be configured to use an AWS key-pair to authenticate (part of the `lakefsConfig` YAML).

### SCIM provisioning (lakeFS Enterprise)

lakeFS Enterprise can serve SCIM 2.0 provisioning to an identity provider such as Okta or Microsoft Entra ID, which then creates, updates and deactivates users and groups in lakeFS. The provider sends its requests to `https://<lakefs domain>/api/scim/v2`, so the ingress must terminate HTTPS on the API or UI domain of lakeFS; the S3 gateway domain routes everything to the gateway and cannot serve them. SCIM runs on the built-in RBAC service (`enterprise.auth.rbac.enabled`, the default), and the server refuses to start with the block enabled beside an external one. The setup guide for each provider is in the lakeFS Enterprise documentation.

OIDC login finds a user SCIM provisioned by the token claim that `auth.oidc.external_user_id_claim_name` names in `lakefsConfig`, `sub` by default. The key sits under `auth.oidc`, not under `auth.providers.oidc` with the provider's URL and client ID. See [Linking provisioned users to SSO logins](https://docs.lakefs.io/security/scim-self-managed/#linking-provisioned-users-to-sso-logins) for the identity provider's `externalId` mapping, the Microsoft Entra ID setup and when to set the key.

Example `my-values.yaml` with the tokens held by the chart:

```yaml
enterprise:
  enabled: true
  auth:
    scim:
      enabled: true
      # the token entered in the provider's provisioning settings; list two while rotating
      tokens:
        - <scim-bearer-token>
      defaultUserGroup: Developers
      defaultGroupPolicy: FSReadAll
```

With `existingSecret`, the secret holds the tokens as a JSON list under the key named by `secretKeys.scimTokens`:

```bash
kubectl create secret generic my-lakefs-secrets --from-literal=scim_tokens='["<scim-bearer-token>"]'
```

```yaml
existingSecret: my-lakefs-secrets
secretKeys:
  scimTokens: scim_tokens
```

## Notable Chart Upgrades

### Upgrading to chart version 1.17.0 (audit log maintenance CronJob)

`auditLog.maintenance.retentionDays` was removed, and the chart no longer passes `--retention-days`: lakeFS Enterprise now ignores that flag. It controlled snapshot expiry, so set `auditLog.maintenance.snapshotsRetentionDays` instead (see also `recordsRetentionDays` and `snapshotsRetentionCount`). The chart fails to render if `retentionDays` is still set. The `audit_log.retention_days` config key is ignored as well; if you set it in `lakefsConfig`, move to `audit_log.records_retention_days` / `snapshots_retention_days`.
These settings need lakeFS Enterprise 1.116.0 or later. On an older image, leave them unset and pass `extraArgs: ["--retention-days", "N"]` if you need a snapshot expiry other than the default 90 days.

### Upgrading from chart version 0.9.4 or lower

Introducing changes to the [security model in lakeFS](https://docs.lakefs.io/posts/security_update.html)  
The lakeFS service will not run if the migration version isn't compatible with the binary.
Before running the new version you will be required to run migrate, with the new version.
Please refer to this [upgrade documentation](https://docs.lakefs.io/reference/access-control-lists.html#migrating-from-the-previous-version-of-acls) for more information on the specific migration from RBAC to ACL

### Upgrading from chart version 0.7.XX or lower

If you are using Postgres as your database, make sure your `lakefsConfig` property contains the key `database.type` and that it is set to `postgres`. Before this version, the Helm chart set this property implicitly.

### Upgrading from chart version 0.5.XX or lower (lakeFS v0.70.XX or lower)

Introducing [lakeFS v0.80.0](https://github.com/treeverse/lakeFS/releases/tag/v0.80.0), with **Key Value Store** support. As part of this upgrade, the entire database will be ported to the new KV.
Before performing this upgrade, it is strongly recommended to perform these steps:
* Commit all uncommitted data on branches
* Create a snapshot of your database

In order to prevent loss of data during this process, it is recommended to stop all the pods running `lakeFS`.
This can be achieved by scaling the number of pods down to 0:

```bash
# Stopping all pods running release my-lakefs
kubectl scale --replicas=0 deployment my-lakefs
```

Once all `lakeFS` pods are stopped, you can upgrade using the `upgrade` command

```bash
# Upgrade lakeFS to the latest helm release
helm upgrade -f my-values.yaml my-lakefs lakefs/lakefs --set kv_upgrade=true
```

**Please note the `kv_upgrade` flag, which is required for this upgrade** (It is not required for a fresh installation of `lakeFS` with KV)


## Configurations

| **Parameter**                         | **Description**                                                                                                                                                                                                                                                                      | **Default**                         |
|---------------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|-------------------------------------|
| `secrets.databaseConnectionString`    | PostgreSQL connection string to be used by lakeFS. (Ignored when existingSecret is set)                                                                                                                                                                                              |                                     |
| `secrets.authEncryptSecretKey`        | A random (cryptographically safe) generated string that is used for encryption and HMAC signing. (Ignored when existingSecret is set)                                                                                                                                                |                                     |
| `existingSecret`                      | Name of existing secret to use for the chart's secrets (by default the charts create a secret to hold the authEncryptSecretKey and databaseConnectionString                                                                                                                          |                                     |
| `secretKeys.databaseConnectionString` | Name of key in existing secret to use for a PostgreSQL databaseConnectionString (no default). Only used when sed when `existingSecret is set`                                                                                                                                        |                                     |
| `secretKeys.authEncryptSecretKey`     | Name of key in existing secret to use for authEncryptSecretKey. Only used when existingSecret is set.                                                                                                                                                                                |                                     |
| `lakefsConfig`                        | lakeFS config YAML stringified, as shown above. See [reference](https://docs.lakefs.io/reference/configuration.html) for available configurations.                                                                                                                                   |                                     |
| `replicaCount`                        | Number of lakeFS pods                                                                                                                                                                                                                                                                | `1`                                 |
| `resources`                           | Pod resource requests & limits                                                                                                                                                                                                                                                       | `{}`                                |
| `autoscaling.enabled`                 | Create a `HorizontalPodAutoscaler` (`autoscaling/v2`) for the lakeFS Deployment. When enabled, `replicaCount` is not rendered. CPU/memory targets require requests for that resource (`resources.requests`, `resources.limits` or a namespace `LimitRange`) and metrics-server; without them the HPA reports `<unknown>` and does not scale. With no metrics set, Kubernetes defaults to 80% CPU. Enabling on a running release briefly resets the Deployment to 1 replica until the HPA scales it to `minReplicas` | `false` |
| `autoscaling.minReplicas`, `autoscaling.maxReplicas` | Replica bounds for the HPA | `1`, `5` |
| `autoscaling.targetCPUUtilizationPercentage` | Target average CPU utilization (% of request). Empty to disable | `80` |
| `autoscaling.targetMemoryUtilizationPercentage` | Target average memory utilization (% of request). Empty to disable | `nil` |
| `autoscaling.metrics`                 | Extra `autoscaling/v2` metric specs (`Pods`, `Object`, `External`), passed through verbatim. Requires a custom/external metrics adapter (e.g. prometheus-adapter, KEDA) | `[]` |
| `autoscaling.behavior`                | `autoscaling/v2` scale-up/down behavior, passed through verbatim | `{}` |
| `service.type`                        | Kubernetes service type                                                                                                                                                                                                                                                              | ClusterIP                           |
| `service.port`                        | Kubernetes service external port                                                                                                                                                                                                                                                     | 80                                  |
| `service.trafficDistribution`         | [Traffic distribution](https://kubernetes.io/docs/concepts/services-networking/service/#traffic-distribution) preference for the lakeFS Service (e.g. `PreferClose` for topology-aware, zone-local routing). Requires Kubernetes 1.31+. When empty, the field is omitted.            |                                     |
| `httpRoute.enabled`                   | Render a Gateway API `HTTPRoute` (`gateway.networking.k8s.io/v1`) for the lakeFS Service. Independent of `ingress.enabled`, so both can be enabled during a migration.                                                                                                              | `false`                             |
| `httpRoute.parentRefs`                | Gateway(s) the route attaches to, passed through verbatim (`name`, `namespace`, `sectionName`, `port`). Required when `httpRoute.enabled`.                                                                                                                                          | `[]`                                |
| `httpRoute.hostnames`                 | Route hostnames. Wildcards such as `*.s3.example.com` are allowed for virtual-host style S3 access. Independent of `ingress.hosts`; set them here too when both are enabled. Empty matches every hostname the Gateway listener accepts.| `[]`                                |
| `httpRoute.rules`                     | Route rules. Each renders `matches`, `filters`, `timeouts` and `backendRefs`; `backendRefs` defaults to the lakeFS Service. `0s` timeouts disable the limit (useful for large S3 gateway transfers); per-rule timeouts need Gateway API v1.2+. | `/` PathPrefix to the lakeFS Service |
| `httpRoute.annotations`, `httpRoute.labels` | Extra annotations and labels for the HTTPRoute.                                                                                                                                                                                                                               | `{}`                                |
| `extraEnvVars`                        | Adds additional environment variables to the deployment (in yaml syntax)                                                                                                                                                                                                             | `{}` See [values.yaml](values.yaml) |
| `extraManifests`                      | Extra Kubernetes objects to deploy with the release, as a list (or a map whose values are objects). Items can be maps or strings and are rendered with `tpl`, so template expressions like `{{ .Release.Name }}` work. | `nil`                                |
| `extraEnvVarsSecret`                  | Name of a Kubernetes secret containing extra environment variables                                                                                                                                                                                                                   |                                     |
| `s3Fallback.enabled`                  | If set to true, an [S3Proxy](https://github.com/gaul/s3proxy) container will be started. Requests to lakeFS S3 gateway with a non-existing repository will be forwarded to this container.                                                                                           |                                     |
| `s3Fallback.aws_access_key`           | An AWS access key to be used by the S3Proxy for authentication                                                                                                                                                                                                                       |                                     |
| `s3Fallback.aws_secret_key`           | An AWS secret key to be used by the S3Proxy for authentication                                                                                                                                                                                                                       |                                     |
| `gcpFallback.enabled`                 | If set to true, an [GCP Proxy](https://github.com/GoogleCloudPlatform/cloud-sql-proxy) container will be started.                                                                                                                                                                    |                                     |
| `gcpFallback.instance`                | The instance to connect to. See the example above for the format.                                                                                                                                                                                                                                                        |                                     |
| `committedLocalCacheVolume`           | A volume definition to be mounted by lakeFS and used for caching committed metadata. See [here](https://kubernetes.io/docs/concepts/storage/volumes/#volume-types) for a list of supported volume types. The default values.yaml file shows an example of how to use this parameter. |                                     |
| `serviceAccount.name`                 | Name of the service account to use for the lakeFS pods. If not set, use the `default` service account.                                                                                                                                                                               |                                     |
| `iqs.enabled`                         | Deploy IQS (Iceberg Query Service), an **internal** service. lakeFS Enterprise only (requires `enterprise.enabled`). Also sets the server's `iceberg_query.enabled`, `endpoint`, `token` and `results_location`. | `false` |
| `iqs.resultsLocation`                 | Required when `iqs.enabled`. Where lakeFS stores query results (`iceberg_query.results_location`).                                                                                                                                                                          |                                     |
| `iqs.resultsStorageId`                | Blockstore id for `iqs.resultsLocation` (`iceberg_query.results_storage_id`), for multi-blockstore setups.                                                                                                                                                                   |                                     |
| `iqs.podSecurityContext` / `iqs.securityContext` | Pod-level / container-level security context for IQS                                                                                                                                                                                                                  | `{}`                                |
| `iqs.resources`                       | IQS resource requests & limits. The memory limit also caps DuckDB's memory use.                                                                                                                                                                                                       | requests `500m`/`1Gi`, limit memory `2Gi` |
| `iqs.image.repository` / `iqs.image.tag` | IQS image                                                                                                                                                                                                                                                                        | `treeverse/lakefs-iqs` / `0.1.1` |
| `iqs.replicaCount`                    | Number of IQS pods                                                                                                                                                                                                                                                                   | `1`                                 |
| `iqs.extraEnvVars` / `iqs.extraEnvVarsSecret` | Extra env vars for IQS (`IQS_*` configure the service, e.g. `IQS_LOGGING_LEVEL`)                                                                                                                                                                                  |                                     |
| `secrets.iqsToken`                    | Bearer token shared by the lakeFS server and IQS. Required when `iqs.enabled` (ignored when existingSecret is set)                                                                                                                                                                    |                                     |
| `secretKeys.iqsToken`                 | Name of key in existing secret holding the IQS token. Only used when existingSecret is set.                                                                                                                                                                                          | `iqs_token`                         |
| `enterprise.auth.scim.enabled`        | Serve SCIM 2.0 provisioning at `/api/scim/v2`, see [SCIM provisioning](#scim-provisioning-lakefs-enterprise). lakeFS Enterprise only, on the built-in RBAC service.                                                                                                              | `false`                             |
| `enterprise.auth.scim.tokens`         | Bearer tokens the identity provider may present, a list so that a rotation can hold the old and the new. Required when SCIM is enabled (ignored when existingSecret is set)                                                                                                        | `[]`                                |
| `secretKeys.scimTokens`               | Name of key in existing secret holding the SCIM tokens as a JSON list, e.g. `["<token>"]`. Required when existingSecret is set and SCIM is enabled.                                                                                                                                |                                     |
| `enterprise.auth.scim.defaultUserGroup` | Group every user SCIM creates joins. It must exist and not be provisioned by the provider. Once the installation is set up, the server checks this at startup and refuses to start otherwise; a fresh install is checked from its next start.                                                                                                                                                        |                                     |
| `enterprise.auth.scim.defaultGroupPolicy` | Policy attached to every group SCIM creates; a group SCIM adopts keeps its own policies and gains none. The policy must exist. Once the installation is set up, the server checks this at startup and refuses to start otherwise; a fresh install is checked from its next start. |                                     |
| `enterprise.auth.scim.revokeCredentialsOnDeactivate` | Revoke a user's credentials when the provider deactivates the user.                                                                                                                                                                                                 | `false`                             |
| `auditLog.maintenance.recordsRetentionDays` | Enterprise audit CronJob: passed as `--records-retention-days` when set. Drops audit records older than N days; 0 keeps all. Unset uses lakeFS `audit_log.records_retention_days`. | `null` |
| `auditLog.maintenance.snapshotsRetentionDays` | Enterprise audit CronJob: passed as `--snapshots-retention-days` when set. Keeps snapshots younger than N days; 0 keeps none by age. Unset uses the lakeFS config default. | `null` |
| `auditLog.maintenance.snapshotsRetentionCount` | Enterprise audit CronJob: passed as `--snapshots-retention-count` when set. Keeps at least the latest N snapshots (minimum 1). Unset uses the lakeFS config default. | `null` |
