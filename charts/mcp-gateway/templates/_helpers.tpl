{{/*
Expand the name of the chart.
*/}}
{{- define "mcp-gateway.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name (max 63 chars, DNS-safe).
*/}}
{{- define "mcp-gateway.fullname" -}}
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
Chart name and version, for the helm.sh/chart label.
*/}}
{{- define "mcp-gateway.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels.
*/}}
{{- define "mcp-gateway.labels" -}}
helm.sh/chart: {{ include "mcp-gateway.chart" . }}
{{ include "mcp-gateway.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- with .Values.commonLabels }}
{{ toYaml . }}
{{- end }}
{{- end }}

{{/*
Selector labels (immutable across upgrades).
*/}}
{{- define "mcp-gateway.selectorLabels" -}}
app.kubernetes.io/name: {{ include "mcp-gateway.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Labels of the migration Job's pods. Deliberately NOT the selector labels: pods carrying those
would be matched by the Deployment selector, the Service, the PDB and any required pod
anti-affinity on them, so with one replica per node the Job could not schedule. The name is
cut to 55 characters so "-migrate" always fits into the 63-character label value.
*/}}
{{- define "mcp-gateway.migrateSelectorLabels" -}}
app.kubernetes.io/name: {{ printf "%s-migrate" (include "mcp-gateway.name" . | trunc 55 | trimSuffix "-") }}
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/component: migrate
{{- end }}

{{/*
ServiceAccount name to use.
*/}}
{{- define "mcp-gateway.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "mcp-gateway.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Fully resolved image reference. Digest takes precedence over tag.
*/}}
{{- define "mcp-gateway.image" -}}
{{- $registry := .Values.image.registry -}}
{{- $repo := .Values.image.repository -}}
{{- /* Gateway release tags and the chart appVersion are unified. */ -}}
{{- $tag := default (printf "v%s" .Chart.AppVersion) .Values.image.tag -}}
{{- $base := $repo -}}
{{- if $registry -}}
{{- $base = printf "%s/%s" $registry $repo -}}
{{- end -}}
{{- if .Values.image.digest -}}
{{- printf "%s@%s" $base .Values.image.digest -}}
{{- else -}}
{{- printf "%s:%s" $base $tag -}}
{{- end -}}
{{- end }}

{{/*
Name of the Secret holding sensitive env vars (existing takes precedence).
*/}}
{{- define "mcp-gateway.secretName" -}}
{{- if .Values.secret.existingSecret }}
{{- .Values.secret.existingSecret }}
{{- else }}
{{- include "mcp-gateway.fullname" . }}
{{- end }}
{{- end }}

{{/*
Whether a Secret reference should be wired into the pod (existing or chart-managed).
*/}}
{{- define "mcp-gateway.usesSecret" -}}
{{- if or .Values.secret.existingSecret .Values.secret.create -}}
true
{{- end -}}
{{- end }}

{{/*
Validate that route and ingress are not both enabled.
*/}}
{{- define "mcp-gateway.validateRouting" -}}
{{- if and .Values.route.enabled .Values.ingress.enabled -}}
{{- fail "route.enabled and ingress.enabled cannot both be true. Use Route (OpenShift) or Ingress (vanilla Kubernetes), not both." -}}
{{- end -}}
{{- end -}}

{{/*
Env entries for outboundProxy, or nothing when it is off.
*/}}
{{- define "mcp-gateway.outboundProxyEnv" -}}
{{- with .Values.outboundProxy -}}
{{- if .enabled -}}
{{- $owned := list "NODE_USE_ENV_PROXY" "HTTPS_PROXY" "HTTP_PROXY" "NO_PROXY" "CHECKPOINT_DISABLE" -}}
{{- range $.Values.extraEnv -}}
{{- if has (upper (toString .name)) $owned -}}
{{- fail (printf "outboundProxy.enabled sets %s; remove it from extraEnv" .name) -}}
{{- end -}}
{{- end -}}
{{- $noProxy := concat (list "localhost" "127.0.0.1" "::1" ".svc" ".cluster.local") (default (list) .noProxy) -}}
- name: NODE_USE_ENV_PROXY
  value: "1"
- name: HTTPS_PROXY
  valueFrom:
    secretKeyRef:
      name: {{ .existingSecret | quote }}
      key: {{ .secretKey | quote }}
- name: HTTP_PROXY
  valueFrom:
    secretKeyRef:
      name: {{ .existingSecret | quote }}
      key: {{ .secretKey | quote }}
- name: NO_PROXY
  value: {{ join "," $noProxy | quote }}
- name: CHECKPOINT_DISABLE
  value: "1"
{{- end -}}
{{- end -}}
{{- end -}}
