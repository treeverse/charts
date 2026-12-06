{{/* vim: set filetype=mustache: */}}
{{/*
Expand the name of the chart.
*/}}
{{- define "lakefs.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "lakefs.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "lakefs.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "lakefs.labels" -}}
helm.sh/chart: {{ include "lakefs.chart" . }}
{{ include "lakefs.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "lakefs.selectorLabels" -}}
app: {{ include "lakefs.name" . }}
app.kubernetes.io/name: {{ include "lakefs.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "lakefs.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "lakefs.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Define which repository to use according to the following:
1. Explicitly defined
2. Otherwise if enterprise is enabled - take enterprise image
3. Otherwise use OSS image
*/}}
{{- define "lakefs.repository" -}}
{{- if not .Values.image.repository }}
{{- if (.Values.enterprise).enabled }}
{{- default "treeverse/lakefs-enterprise" .Values.image.repository }}
{{- else }}
{{- default "treeverse/lakefs" .Values.image.repository }}
{{- end }}
{{- else }}
{{- default .Values.image.repository }}
{{- end }}
{{- end }}

{{/*
Select the image tag. An explicit .Values.image.tag wins (back-compat override).
Otherwise pick community or enterprise tag based on the enterprise flag so each
variant can release on its own cadence.
*/}}
{{- define "lakefs.tag" -}}
{{- if .Values.image.tag }}
{{- .Values.image.tag }}
{{- else if (.Values.enterprise).enabled }}
{{- required "image.enterprise.tag is required when enterprise.enabled is true" (((.Values.image).enterprise).tag) }}
{{- else }}
{{- required "image.community.tag is required" (((.Values.image).community).tag) }}
{{- end }}
{{- end }}

{{- define "lakefs.checkDeprecated" -}}
{{- if .Values.fluffy -}}
{{- fail "Fluffy configuration detected. Please migrate to lakeFS Enterprise auth configuration and use treeverse/lakefs-enterprise docker image. See migration guide: https://docs.lakefs.io/latest/enterprise/upgrade/#kubernetes-migrating-with-helm-from-fluffy-to-new-lakefs-enterprise." -}}
{{- end -}}
{{- end -}}

{{/*
Replication resource full name
*/}}
{{- define "replication.fullname" -}}
{{- $name := include "lakefs.fullname" . }}
{{- printf "%s-replication" $name | trunc 63 }}
{{- end }}

{{/*
Replication common labels
*/}}
{{- define "replication.labels" -}}
helm.sh/chart: {{ include "lakefs.chart" . }}
{{ include "replication.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Replication selector labels
*/}}
{{- define "replication.selectorLabels" -}}
app.kubernetes.io/name: {{ include "lakefs.name" . }}-replication
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: replication
app: {{ include "lakefs.name" . }}-replication
{{- end }}

{{/*
Audit maintenance resource full name
*/}}
{{- define "audit.fullname" -}}
{{- $name := include "lakefs.fullname" . }}
{{- printf "%s-audit-maintain" $name | trunc 63 }}
{{- end }}

{{/*
Audit maintenance common labels
*/}}
{{- define "audit.labels" -}}
helm.sh/chart: {{ include "lakefs.chart" . }}
{{ include "audit.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Audit maintenance selector labels
*/}}
{{- define "audit.selectorLabels" -}}
app.kubernetes.io/name: {{ include "lakefs.name" . }}-audit-maintain
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: audit-maintain
app: {{ include "lakefs.name" . }}-audit-maintain
{{- end }}

{{- define "lakefs.dockerConfigJson" }}
{{- $token := .Values.image.privateRegistry.secretToken }}
{{- $username := "externallakefs" }}
{{- $registry := "https://index.docker.io/v1/" }}
{{- printf "{\"auths\":{\"%s\":{\"username\":\"%s\",\"password\":\"%s\",\"auth\":\"%s\"}}}" $registry $username $token (printf "%s:%s" $username $token | b64enc) | b64enc }}
{{- end }}

{{/*
SCIM bearer tokens held by the chart, as the JSON list the lakeFS server reads
from its environment. Fails when SCIM is enabled and none is set.
*/}}
{{- define "lakefs.scimTokens" -}}
{{- $tokens := (((.Values.enterprise).auth).scim).tokens -}}
{{- if not $tokens }}{{ fail "enterprise.auth.scim.tokens is required when enterprise.auth.scim.enabled is true (or use existingSecret + secretKeys.scimTokens)" }}{{ end -}}
{{- toJson $tokens -}}
{{- end }}

{{/*
Pod annotation that rolls the lakeFS pods when a chart-managed SCIM token
changes. Tokens in existingSecret are not visible to the chart.
*/}}
{{- define "lakefs.scimTokensChecksum" -}}
{{- if and (.Values.enterprise).enabled (((.Values.enterprise).auth).scim).enabled (not .Values.existingSecret) }}
checksum/scim-tokens: {{ include "lakefs.scimTokens" . | sha256sum }}
{{- end }}
{{- end }}

{{/*
GOMEMLIMIT as 90% of the given resources' memory limit, in MiB; empty when no limit.
*/}}
{{- define "lakefs.goMemLimit" -}}
{{- $res := . | default dict -}}
{{- $lim := dig "limits" "memory" "" $res -}}
{{- if $lim -}}
{{- $bytes := 0.0 -}}
{{- if or (kindIs "float64" $lim) (kindIs "int64" $lim) (kindIs "int" $lim) -}}
{{- $bytes = float64 $lim -}}
{{- else -}}
{{- $s := toString $lim -}}
{{- $num := regexFind "^[0-9]+(\\.[0-9]+)?" $s -}}
{{- $unit := trimPrefix $num $s -}}
{{- $mult := dict "" 1.0 "k" 1e3 "M" 1e6 "G" 1e9 "T" 1e12 "Ki" 1024.0 "Mi" 1048576.0 "Gi" 1073741824.0 "Ti" 1099511627776.0 -}}
{{- if or (not $num) (not (hasKey $mult $unit)) -}}
{{- fail (printf "cannot derive GOMEMLIMIT from memory limit %q" $s) -}}
{{- end -}}
{{- $bytes = mulf (float64 $num) (get $mult $unit) -}}
{{- end -}}
{{- printf "%dMiB" (int64 (floor (divf (mulf $bytes 0.9) 1048576.0))) -}}
{{- end -}}
{{- end -}}
