# XTC Kubernetes — Envoy Gateway & TLS Setup

Dokumentasi instalasi dan konfigurasi **Envoy Gateway + Gateway API + cert-manager + Let's Encrypt** untuk project XTC.

---

## 1. Architecture

```text
                         Internet
                            │
                            ▼
                  ┌───────────────────┐
                  │ DigitalOcean LB   │
                  │ 188.166.205.113   │
                  └─────────┬─────────┘
                            │
                            ▼
                  ┌───────────────────┐
                  │   Envoy Gateway   │
                  │ GatewayClass      │
                  │ envoy-gateway     │
                  └─────────┬─────────┘
                            │
              ┌─────────────┴─────────────┐
              │                           │
              ▼                           ▼
     xtcindonesia.id             api.xtcindonesia.id
              │                           │
              ▼                           ▼
       HTTPRoute                   HTTPRoute
              │                           │
              ▼                           ▼
 xtc-xtc-web-service       xtc-xtc-backend-service
           :80                       :3000
```

---

# 2. Namespaces

Namespace yang digunakan:

```bash
kubectl get ns
```

Relevant namespaces:

```text
envoy-gateway-system
cert-manager
xtc
```

---

# 3. Gateway API CRDs

Gateway API CRDs sudah tersedia di cluster.

Cek:

```bash
kubectl get crd | grep gateway.networking.k8s.io
```

CRD yang digunakan:

```text
gatewayclasses.gateway.networking.k8s.io
gateways.gateway.networking.k8s.io
httproutes.gateway.networking.k8s.io
```

> Catatan:
>
> Gateway API CRDs sudah ada sebelum Envoy Gateway dipasang. Karena terdapat konflik ownership/schema pada beberapa CRD, Envoy Gateway Helm installation menggunakan `--skip-crds`.

---

# 4. Envoy Gateway

## Version

```text
Envoy Gateway v1.4.6
```

## Installation

```bash
helm upgrade --install eg \
  oci://docker.io/envoyproxy/gateway-helm \
  --version v1.4.6 \
  -n envoy-gateway-system \
  --create-namespace \
  --skip-crds
```

## Verification

```bash
kubectl get pods -n envoy-gateway-system
```

Expected:

```text
envoy-gateway-xxxxxxxxxx-xxxxx   1/1   Running
```

Check Helm:

```bash
helm list -n envoy-gateway-system
```

---

# 5. GatewayClass

GatewayClass dibuat untuk menghubungkan Gateway API dengan Envoy Gateway controller.

File:

```text
K8S/CORE/2.gateway/gatewayclass.yaml
```

Configuration:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata:
  name: envoy-gateway
spec:
  controllerName: gateway.envoyproxy.io/gatewayclass-controller
```

Apply:

```bash
kubectl apply -f K8S/CORE/2.gateway/gatewayclass.yaml
```

Verification:

```bash
kubectl get gatewayclass
```

Expected:

```text
NAME            CONTROLLER                                      ACCEPTED
envoy-gateway   gateway.envoyproxy.io/gatewayclass-controller   True
```

---

# 6. cert-manager

## Version

```text
cert-manager v1.20.1
```

## Installation

cert-manager menggunakan Helm repository Jetstack.

Upgrade/install:

```bash
helm upgrade --install cert-manager jetstack/cert-manager \
  -n cert-manager \
  --create-namespace \
  --version v1.20.1 \
  --set crds.enabled=true
```

> Pada upgrade dari versi sebelumnya, digunakan:
>
> ```bash
> --reset-then-reuse-values
> ```
>
> untuk mempertahankan custom values yang masih relevan sambil menggunakan schema/default values chart baru.

---

# 7. Enable Gateway API pada cert-manager

cert-manager harus diaktifkan untuk menggunakan Gateway API sebagai HTTP-01 solver.

Configuration:

```yaml
config:
  apiVersion: controller.config.cert-manager.io/v1alpha1
  kind: ControllerConfiguration
  enableGatewayAPI: true
```

Command yang berhasil digunakan:

```bash
helm upgrade cert-manager jetstack/cert-manager \
  -n cert-manager \
  --version v1.20.1 \
  --reset-then-reuse-values \
  --set crds.enabled=true \
  --set config.apiVersion=controller.config.cert-manager.io/v1alpha1 \
  --set config.kind=ControllerConfiguration \
  --set config.enableGatewayAPI=true
```

Verification:

```bash
kubectl get pods -n cert-manager
```

Expected:

```text
cert-manager             1/1 Running
cert-manager-cainjector  1/1 Running
cert-manager-webhook     1/1 Running
```

---

# 8. ClusterIssuer Let's Encrypt

ClusterIssuer yang digunakan:

```text
letsencrypt
```

Configuration:

```yaml
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt
spec:
  acme:
    email: admin@xtcindonesia.id
    server: https://acme-v02.api.letsencrypt.org/directory
    privateKeySecretRef:
      name: letsencrypt
    solvers:
      - http01:
          gatewayHTTPRoute:
            parentRefs:
              - group: gateway.networking.k8s.io
                kind: Gateway
                name: envoy-gateway
                namespace: envoy-gateway-system
```

Verification:

```bash
kubectl get clusterissuer letsencrypt
```

Expected:

```text
NAME         READY
letsencrypt  True
```

Detailed check:

```bash
kubectl describe clusterissuer letsencrypt
```

Expected:

```text
Ready=True
Reason=ACMEAccountRegistered
```

---

# 9. Envoy Gateway

Gateway dibuat di namespace:

```text
envoy-gateway-system
```

Name:

```text
envoy-gateway
```

Configuration:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: envoy-gateway
  namespace: envoy-gateway-system

spec:
  gatewayClassName: envoy-gateway

  listeners:

    # HTTP
    - name: http
      port: 80
      protocol: HTTP
      allowedRoutes:
        namespaces:
          from: All
        kinds:
          - group: gateway.networking.k8s.io
            kind: HTTPRoute

    # HTTPS - Main Domain
    - name: https-xtcindonesia-id
      hostname: xtcindonesia.id
      port: 443
      protocol: HTTPS
      tls:
        mode: Terminate
        certificateRefs:
          - group: ""
            kind: Secret
            name: xtcindonesia-id-tls
      allowedRoutes:
        namespaces:
          from: All
        kinds:
          - group: gateway.networking.k8s.io
            kind: HTTPRoute

    # HTTPS - API
    - name: https-api-xtcindonesia-id
      hostname: api.xtcindonesia.id
      port: 443
      protocol: HTTPS
      tls:
        mode: Terminate
        certificateRefs:
          - group: ""
            kind: Secret
            name: api-xtcindonesia-id-tls
      allowedRoutes:
        namespaces:
          from: All
        kinds:
          - group: gateway.networking.k8s.io
            kind: HTTPRoute
```

Apply:

```bash
kubectl apply -f K8S/CORE/2.gateway/envoy-gateway.yaml
```

---

# 10. Gateway Verification

```bash
kubectl get gateway -n envoy-gateway-system
```

Current public LoadBalancer IP:

```text
188.166.205.113
```

Expected:

```text
NAME            CLASS           ADDRESS           PROGRAMMED
envoy-gateway   envoy-gateway   188.166.205.113   True
```

Detailed:

```bash
kubectl describe gateway envoy-gateway \
  -n envoy-gateway-system
```

Expected:

```text
Accepted=True
Programmed=True
```

---

# 11. TLS Certificates

Two separate certificates are used.

## Main Domain

Certificate:

```text
xtcindonesia-id
```

Secret:

```text
xtcindonesia-id-tls
```

Configuration:

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: xtcindonesia-id
  namespace: envoy-gateway-system
spec:
  secretName: xtcindonesia-id-tls

  issuerRef:
    name: letsencrypt
    kind: ClusterIssuer

  dnsNames:
    - xtcindonesia.id
```

---

## API Domain

Certificate:

```text
api-xtcindonesia-id
```

Secret:

```text
api-xtcindonesia-id-tls
```

Configuration:

```yaml
apiVersion: cert-manager.io/v1
kind: Certificate
metadata:
  name: api-xtcindonesia-id
  namespace: envoy-gateway-system
spec:
  secretName: api-xtcindonesia-id-tls

  issuerRef:
    name: letsencrypt
    kind: ClusterIssuer

  dnsNames:
    - api.xtcindonesia.id
```

---

# 12. Certificate Verification

```bash
kubectl get certificate \
  -n envoy-gateway-system
```

Current status:

```text
NAME                  READY   SECRET
api-xtcindonesia-id   True    api-xtcindonesia-id-tls
xtcindonesia-id       True    xtcindonesia-id-tls
```

This confirms Let's Encrypt certificates have been successfully issued.

---

# 13. ACME Challenge

Initially the ACME challenge failed because Gateway API integration on cert-manager was disabled.

Error:

```text
gateway api is not enabled
```

After upgrading cert-manager to v1.20.1 and enabling:

```yaml
enableGatewayAPI: true
```

the Orders became:

```text
api-xtcindonesia-id   valid
xtcindonesia-id       valid
```

Verification:

```bash
kubectl get order,challenge \
  -n envoy-gateway-system
```

---

# 14. XTC Services

Application services are located in namespace:

```text
xtc
```

Current services:

```bash
kubectl get svc -n xtc
```

Expected:

```text
NAME                      TYPE        PORT
xtc-xtc-backend-service   ClusterIP   3000
xtc-xtc-web-service       ClusterIP   80
```

Backend:

```text
xtc-xtc-backend-service:3000
```

Frontend:

```text
xtc-xtc-web-service:80
```

---

# 15. HTTPRoute — Frontend

Hostname:

```text
xtcindonesia.id
```

Route:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: xtcindonesia-id-route
  namespace: xtc

spec:
  parentRefs:
    - group: gateway.networking.k8s.io
      kind: Gateway
      name: envoy-gateway
      namespace: envoy-gateway-system

  hostnames:
    - xtcindonesia.id

  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /

      backendRefs:
        - name: xtc-xtc-web-service
          port: 80
          weight: 1
```

Important:

```text
Gateway:
envoy-gateway

Namespace:
envoy-gateway-system

Backend:
xtc-xtc-web-service:80
```

---

# 16. HTTPRoute — Backend API

Hostname:

```text
api.xtcindonesia.id
```

Route:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: api-xtcindonesia-id-route
  namespace: xtc

spec:
  parentRefs:
    - group: gateway.networking.k8s.io
      kind: Gateway
      name: envoy-gateway
      namespace: envoy-gateway-system

  hostnames:
    - api.xtcindonesia.id

  rules:
    - matches:
        - path:
            type: PathPrefix
            value: /

      backendRefs:
        - name: xtc-xtc-backend-service
          port: 3000
          weight: 1
```

---

# 17. HTTPRoute Verification

Frontend:

```bash
kubectl describe httproute \
  xtcindonesia-id-route \
  -n xtc
```

Expected:

```text
Accepted=True
ResolvedRefs=True
```

Example successful status:

```text
Message: Route is accepted
Reason: Accepted
Status: True
Type: Accepted
```

and:

```text
Message: Resolved all the Object references for the Route
Reason: ResolvedRefs
Status: True
Type: ResolvedRefs
```

API:

```bash
kubectl describe httproute \
  api-xtcindonesia-id-route \
  -n xtc
```

Expected:

```text
Accepted=True
ResolvedRefs=True
```

---

# 18. DNS

Both domains must point to the Envoy Gateway LoadBalancer:

```text
xtcindonesia.id       A    188.166.205.113
api.xtcindonesia.id   A    188.166.205.113
```

Check:

```bash
dig +short xtcindonesia.id
dig +short api.xtcindonesia.id
```

Expected:

```text
188.166.205.113
```

---

# 19. End-to-End Flow

## Main Website

```text
https://xtcindonesia.id
          │
          ▼
188.166.205.113
          │
          ▼
Envoy Gateway
          │
          ▼
https-xtcindonesia-id
          │
          ▼
HTTPRoute
xtcindonesia-id-route
          │
          ▼
xtc-xtc-web-service:80
          │
          ▼
XTC Web/Vue Pod
```

## API

```text
https://api.xtcindonesia.id
          │
          ▼
188.166.205.113
          │
          ▼
Envoy Gateway
          │
          ▼
https-api-xtcindonesia-id
          │
          ▼
HTTPRoute
api-xtcindonesia-id-route
          │
          ▼
xtc-xtc-backend-service:3000
          │
          ▼
XTC Backend Pod
```

---

# 20. Validation Commands

## Check GatewayClass

```bash
kubectl get gatewayclass
```

## Check Gateway

```bash
kubectl get gateway \
  -n envoy-gateway-system
```

## Check Certificates

```bash
kubectl get certificate \
  -n envoy-gateway-system
```

## Check TLS Secrets

```bash
kubectl get secret \
  -n envoy-gateway-system | grep tls
```

## Check HTTPRoutes

```bash
kubectl get httproute -n xtc
```

## Check Services

```bash
kubectl get svc -n xtc
```

## Check Endpoints

```bash
kubectl get endpoints -n xtc
```

## Check Pods

```bash
kubectl get pods -n xtc -o wide
```

---

# 21. External Testing

Frontend:

```bash
curl -vk https://xtcindonesia.id/
```

API:

```bash
curl -vk https://api.xtcindonesia.id/
```

Simple status:

```bash
curl -I https://xtcindonesia.id/
```

```bash
curl -I https://api.xtcindonesia.id/
```

---

# 22. Troubleshooting

## Gateway not programmed

```bash
kubectl describe gateway \
  envoy-gateway \
  -n envoy-gateway-system
```

Check:

```text
Accepted=True
Programmed=True
```

---

## HTTPRoute not accepted

```bash
kubectl describe httproute \
  xtcindonesia-id-route \
  -n xtc
```

Check:

```text
Accepted=True
```

---

## BackendNotFound

If status shows:

```text
Reason: BackendNotFound
```

check:

```bash
kubectl get svc -n xtc
```

Make sure `backendRefs.name` exactly matches the Service name.

---

## ResolvedRefs=False

Check:

```bash
kubectl describe httproute \
  xtcindonesia-id-route \
  -n xtc
```

Typical causes:

- Service does not exist
- Wrong Service name
- Wrong Service port
- Cross-namespace reference not permitted

---

## Certificate not ready

```bash
kubectl get certificate -n envoy-gateway-system
```

Then:

```bash
kubectl get order,challenge \
  -n envoy-gateway-system
```

Detailed:

```bash
kubectl describe certificate \
  xtcindonesia-id \
  -n envoy-gateway-system
```

---

# 23. Important Configuration Rules

### Gateway namespace

Gateway:

```text
envoy-gateway-system
```

### Application namespace

Application:

```text
xtc
```

### GatewayClass

```text
envoy-gateway
```

### Gateway

```text
envoy-gateway
```

### ClusterIssuer

```text
letsencrypt
```

### TLS secrets

```text
xtcindonesia-id-tls
api-xtcindonesia-id-tls
```

### Main domain

```text
xtcindonesia.id
```

### API domain

```text
api.xtcindonesia.id
```

### LoadBalancer

```text
188.166.205.113
```

---

# 24. Current Production Status

| Component | Status |
|---|---|
| Kubernetes / DOKS | ✅ |
| Gateway API CRDs | ✅ |
| Envoy Gateway v1.4.6 | ✅ |
| GatewayClass `envoy-gateway` | ✅ |
| Gateway `envoy-gateway` | ✅ |
| LoadBalancer | ✅ `188.166.205.113` |
| cert-manager v1.20.1 | ✅ |
| Gateway API integration | ✅ |
| ClusterIssuer `letsencrypt` | ✅ |
| `xtcindonesia.id` certificate | ✅ |
| `api.xtcindonesia.id` certificate | ✅ |
| Frontend HTTPRoute | ✅ Accepted / Resolved |
| Backend HTTPRoute | ✅ Expected to use same Gateway |
| HTTPS | ✅ |
| XTC frontend Service | ✅ |
| XTC backend Service | ✅ |

---

# 25. Final Architecture

```text
                         INTERNET
                            │
                            │ HTTPS :443
                            ▼
                ┌───────────────────────┐
                │ DigitalOcean LB       │
                │ 188.166.205.113       │
                └───────────┬───────────┘
                            │
                            ▼
              ┌───────────────────────────┐
              │       Envoy Gateway       │
              │                           │
              │ GatewayClass:             │
              │ envoy-gateway             │
              │                           │
              │ Gateway:                  │
              │ envoy-gateway             │
              └─────────────┬─────────────┘
                            │
              ┌─────────────┴──────────────┐
              │                            │
              ▼                            ▼
   xtcindonesia.id              api.xtcindonesia.id
              │                            │
              ▼                            ▼
         HTTPRoute                    HTTPRoute
              │                            │
              ▼                            ▼
   xtc-xtc-web-service        xtc-xtc-backend-service
            :80                         :3000
              │                            │
              ▼                            ▼
        XTC Web/Vue                 XTC Backend
```

---

## Status

**XTC Envoy Gateway + Let's Encrypt TLS infrastructure is operational.**

The remaining application-level troubleshooting, if any `404` is still returned, should focus on:

```text
HTTPRoute
    ↓
Service
    ↓
Endpoints
    ↓
Pod
    ↓
Application
```

and **not on the Envoy Gateway TLS configuration**, because Gateway, certificates, and HTTPRoute reference resolution have already been successfully validated.