{{/*
Expand the name of the chart.
*/}}
{{- define "xguard.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "xguard.fullname" -}}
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
{{- define "xguard.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "xguard.labels" -}}
helm.sh/chart: {{ include "xguard.chart" . }}
{{ include "xguard.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "xguard.selectorLabels" -}}
app.kubernetes.io/name: {{ include "xguard.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "xguard.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "xguard.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Secret with the Edge and Gateway adoption tokens. The sub-chart defaults use the same name
("<release>-xguard-adoption"), so keep the two in sync when changing it.
*/}}
{{- define "xguard.adoptionSecretName" -}}
{{- .Values.autoAdoption.existingSecret | default (printf "%s-xguard-adoption" .Release.Name) }}
{{- end }}

{{/*
Full names of the bundled sub-charts, computed with their own helpers.
*/}}
{{- define "xguard.proxyFullname" -}}
{{- include "xguard-proxy.fullname" (dict "Values" (index .Values "xguard-proxy") "Chart" (dict "Name" "xguard-proxy") "Release" .Release) }}
{{- end }}
{{- define "xguard.gatewayFullname" -}}
{{- include "xguard-gateway.fullname" (dict "Values" (index .Values "xguard-gateway") "Chart" (dict "Name" "xguard-gateway") "Release" .Release) }}
{{- end }}

{{/*
Whether Core adopts the bundled Edge and Gateway at its first start.
*/}}
{{- define "xguard.autoAdopt" -}}
{{- if and .Values.autoAdoption.enabled (index .Values "xguard-proxy" "enabled") (index .Values "xguard-gateway" "enabled") }}true{{ end }}
{{- end }}

{{/*
gRPC endpoints of pod 0 of the bundled Edge and Gateway StatefulSets (headless services).
*/}}
{{- define "xguard.adoptEdgeEndpoint" -}}
{{- $name := include "xguard.proxyFullname" . }}
{{- printf "%s-0.%s-grpc-headless.%s.svc:%v" $name $name .Release.Namespace ((index .Values "xguard-proxy").service.grpc.port | default 50051) }}
{{- end }}
{{- define "xguard.adoptGatewayEndpoint" -}}
{{- $name := include "xguard.gatewayFullname" . }}
{{- printf "%s-0.%s-grpc-headless.%s.svc:%v" $name $name .Release.Namespace ((index .Values "xguard-gateway").service.grpc.port | default 50066) }}
{{- end }}
