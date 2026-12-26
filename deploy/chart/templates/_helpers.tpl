{{- define "store.selector" -}}
app.kubernetes.io/name: {{ .Chart.Name }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "store.labels" -}}
{{ include "store.selector" . }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end }}

{{- define "store.image" -}}
{{ .Values.image.repository }}:{{ required "image.tag is needed: the id of a commit" .Values.image.tag }}
{{- end }}

{{- define "store.notificationsImage" -}}
{{ .Values.notifications.image.repository }}:{{ .Values.image.tag }}
{{- end }}

{{/* Nothing here talks to Kubernetes, and nothing needs any right on its node. */}}
{{- define "store.pod" -}}
automountServiceAccountToken: false
securityContext:
  runAsNonRoot: true
  runAsUser: 1000
  runAsGroup: 1000
  fsGroup: 1000
  seccompProfile: { type: RuntimeDefault }
{{- end }}

{{- define "store.container" -}}
imagePullPolicy: {{ .Values.image.pullPolicy }}
securityContext:
  allowPrivilegeEscalation: false
  capabilities: { drop: [ALL] }
{{- end }}

{{- define "store.databaseEnv" -}}
- name: DATABASE_HOST
  value: {{ required "database.host is needed" .Values.database.host | quote }}
- name: DATABASE_PORT
  value: {{ .Values.database.port | quote }}
- name: DATABASE_USERNAME
  value: {{ .Values.database.user | quote }}
- name: HOST
  value: {{ required "host is needed" .Values.host | quote }}
{{- end }}

{{- define "store.env" -}}
envFrom:
  - secretRef: { name: {{ .Values.secret }} }
env:
  {{- include "store.databaseEnv" . | nindent 2 }}
  - name: NOTIFICATIONS_URL
    value: http://{{ .Release.Name }}-notifications:3400
  {{- range $name, $value := .Values.env }}
  - name: {{ $name }}
    value: {{ $value | quote }}
  {{- end }}
{{- end }}

{{/* Only the secrets it needs: with SECRET_KEY_BASE of the store it could sign in as anybody. */}}
{{- define "store.notificationsEnv" -}}
env:
  {{- include "store.databaseEnv" . | nindent 2 }}
  - name: STORE_URL
    value: https://{{ .Values.host }}
  - name: DATABASE_PASSWORD
    valueFrom: { secretKeyRef: { name: {{ .Values.secret }}, key: DATABASE_PASSWORD } }
  - name: NOTIFICATIONS_TOKEN
    valueFrom: { secretKeyRef: { name: {{ .Values.secret }}, key: NOTIFICATIONS_TOKEN } }
  # Rails does not start without one. The service signs nothing with it.
  - name: SECRET_KEY_BASE
    valueFrom: { secretKeyRef: { name: {{ .Values.secret }}, key: NOTIFICATIONS_TOKEN } }
  - name: SMTP_PASSWORD
    valueFrom: { secretKeyRef: { name: {{ .Values.secret }}, key: SMTP_PASSWORD, optional: true } }
  {{- range $name, $value := .Values.notifications.env }}
  - name: {{ $name }}
    value: {{ $value | quote }}
  {{- end }}
{{- end }}
