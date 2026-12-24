{{/*
Chart name and version label.
*/}}
{{- define "spring-boot-demo.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels for all resources.
*/}}
{{- define "spring-boot-demo.labels" -}}
helm.sh/chart: {{ include "spring-boot-demo.chart" . }}
{{ include "spring-boot-demo.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels for the main Spring Boot application.
Retains app: {{ .Release.Name }} for Service / ServiceMonitor compatibility.
*/}}
{{- define "spring-boot-demo.selectorLabels" -}}
app: {{ .Release.Name }}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Common labels for in-cluster Redis resources.
*/}}
{{- define "spring-boot-demo.redisLabels" -}}
helm.sh/chart: {{ include "spring-boot-demo.chart" . }}
{{ include "spring-boot-demo.redisSelectorLabels" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels for in-cluster Redis.
*/}}
{{- define "spring-boot-demo.redisSelectorLabels" -}}
app: {{ .Release.Name }}-redis
app.kubernetes.io/name: {{ .Chart.Name }}-redis
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
ServiceAccount name to use.
*/}}
{{- define "spring-boot-demo.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default .Release.Name .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
ConfigMap name for non-secret application configuration.
*/}}
{{- define "spring-boot-demo.configMapName" -}}
{{- printf "%s-config" .Release.Name }}
{{- end }}

{{/*
Fail-Fast resolution for Redis connection host.
*/}}
{{- define "spring-boot-demo.redisHost" -}}
{{- if .Values.redis.enabled }}
{{- printf "%s-redis-service" .Release.Name }}
{{- else }}
{{- required "redis.external.host is required when redis.enabled is false" .Values.redis.external.host }}
{{- end }}
{{- end }}

{{/*
Fail-Fast resolution for Redis connection port.
*/}}
{{- define "spring-boot-demo.redisPort" -}}
{{- if .Values.redis.enabled }}
{{- required "redis.service.port is required when redis.enabled is true" .Values.redis.service.port }}
{{- else }}
{{- required "redis.external.port is required when redis.enabled is false" .Values.redis.external.port }}
{{- end }}
{{- end }}

{{/*
Fail-Fast resolution for Redis auth Kubernetes Secret name and key.
*/}}
{{- define "spring-boot-demo.redisSecretName" -}}
{{- required "redis.auth.existingSecret is required (create the Kubernetes Secret manually; never hardcode passwords)" .Values.redis.auth.existingSecret }}
{{- end }}

{{- define "spring-boot-demo.redisSecretPasswordKey" -}}
{{- required "redis.auth.existingSecretPasswordKey is required" .Values.redis.auth.existingSecretPasswordKey }}
{{- end }}
