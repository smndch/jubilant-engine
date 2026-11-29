{{/*
Labels applied to every resource of the release.
*/}}
{{- define "filedrop.labels" -}}
app.kubernetes.io/name: filedrop
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version }}
{{- end }}

{{/*
Immutable labels that select the pods of the deployment.
*/}}
{{- define "filedrop.selectorLabels" -}}
app.kubernetes.io/name: filedrop
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Name of the StorageClass used by the data volume.
*/}}
{{- define "filedrop.storageClass" -}}
{{- default (printf "%s-gp3" .Release.Name) .Values.persistence.storageClass }}
{{- end }}
