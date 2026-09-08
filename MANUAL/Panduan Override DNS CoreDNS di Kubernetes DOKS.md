# Override DNS Internal dengan CoreDNS Custom ConfigMap

Panduan ini menjelaskan cara melakukan **DNS override di Kubernetes DOKS** menggunakan `coredns-custom`, tanpa mengubah `Corefile` utama yang dikelola oleh DigitalOcean.

## 1. Tujuan

Contoh kasus:

Server Zimbra memiliki private IP:

```text
10.130.249.217
```

Sedangkan DNS publik mengarah ke:

```text
mail.ayosatu.id      → 139.59.112.53
mail.xtcindonesia.id → 139.59.112.53
```

Untuk kebutuhan komunikasi internal Kubernetes, hostname tersebut ingin diarahkan ke private IP:

```text
mail.ayosatu.id      → 10.130.249.217
mail.xtcindonesia.id → 10.130.249.217
```

Dengan demikian aplikasi di dalam Kubernetes dapat mengakses Zimbra melalui network private.

---

# 2. Arsitektur

Sebelum override:

```text
Pod Kubernetes
      |
      | DNS
      v
   CoreDNS
      |
      | mail.ayosatu.id
      v
139.59.112.53
      |
      X
  SMTP timeout
```

Setelah override:

```text
Pod Kubernetes
      |
      | DNS
      v
   CoreDNS
      |
      | mail.ayosatu.id
      v
10.130.249.217
      |
      v
    Zimbra
    SMTP :587
```

---

# 3. Cek Konfigurasi CoreDNS

Pastikan CoreDNS menggunakan custom configuration.

```bash
kubectl -n kube-system get deployment coredns -o yaml
```

Cari bagian:

```yaml
volumeMounts:
  - mountPath: /etc/coredns/custom
    name: custom-config-volume
    readOnly: true
```

dan:

```yaml
volumes:
  - configMap:
      name: coredns-custom
      optional: true
    name: custom-config-volume
```

Kemudian cek `Corefile`:

```bash
kubectl -n kube-system get configmap coredns -o yaml
```

Pastikan terdapat:

```text
import custom/*.override
import custom/*.server
```

Konfigurasi ini memungkinkan CoreDNS membaca konfigurasi tambahan dari:

```text
/etc/coredns/custom/
```

---

# 4. Cek Apakah `coredns-custom` Sudah Ada

```bash
kubectl -n kube-system get configmap coredns-custom
```

Jika belum ada:

```text
Error from server (NotFound):
configmaps "coredns-custom" not found
```

buat ConfigMap baru.

---

# 5. Membuat DNS Override

Buat file:

```bash
nano coredns-custom.yaml
```

Isi:

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: coredns-custom
  namespace: kube-system
data:
  mail.override: |
    hosts {
      10.130.249.217 mail.ayosatu.id
      10.130.249.217 mail.xtcindonesia.id
      fallthrough
    }
```

Keterangan:

| Hostname | Private IP |
|---|---|
| `mail.ayosatu.id` | `10.130.249.217` |
| `mail.xtcindonesia.id` | `10.130.249.217` |

Nama file:

```text
mail.override
```

penting karena `Corefile` menggunakan:

```text
import custom/*.override
```

---

# 6. Apply ConfigMap

```bash
kubectl apply -f coredns-custom.yaml
```

Verifikasi:

```bash
kubectl -n kube-system get configmap coredns-custom -o yaml
```

Expected:

```yaml
data:
  mail.override: |
    hosts {
      10.130.249.217 mail.ayosatu.id
      10.130.249.217 mail.xtcindonesia.id
      fallthrough
    }
```

---

# 7. Restart CoreDNS

Setelah ConfigMap dibuat atau diubah, restart CoreDNS:

```bash
kubectl -n kube-system rollout restart deployment coredns
```

Monitor rollout:

```bash
kubectl -n kube-system rollout status deployment coredns
```

Expected:

```text
deployment "coredns" successfully rolled out
```

Cek pod:

```bash
kubectl -n kube-system get pods -l k8s-app=kube-dns
```

Pastikan semua pod:

```text
READY   STATUS
1/1     Running
1/1     Running
```

---

# 8. Cek Log CoreDNS

```bash
kubectl -n kube-system logs -l k8s-app=kube-dns --tail=100
```

Warning seperti:

```text
[WARNING] No files matching import glob pattern: custom/*.server
```

tidak menjadi masalah apabila memang tidak menggunakan file `.server`.

Yang penting tidak terdapat error seperti:

```text
plugin/errors
Failed to load
Corefile
```

atau error parsing konfigurasi.

---

# 9. Test DNS dari Pod

Masuk ke pod aplikasi:

```bash
kubectl exec -it -n xtc deployment/xtc-xtc-backend-app -- sh
```

Test hostname pertama:

```bash
nslookup mail.ayosatu.id
```

Expected:

```text
Server:     10.108.128.10
Address:    10.108.128.10:53

Name:       mail.ayosatu.id
Address:    10.130.249.217
```

Test hostname kedua:

```bash
nslookup mail.xtcindonesia.id
```

Expected:

```text
Server:     10.108.128.10
Address:    10.108.128.10:53

Name:       mail.xtcindonesia.id
Address:    10.130.249.217
```

---

# 10. Test DNS Menggunakan Node.js

Untuk aplikasi Node.js, sebaiknya test juga menggunakan resolver Node.js.

```bash
node -e "require('dns').lookup('mail.ayosatu.id', (e,a,f)=>console.log({error:e,address:a,family:f}))"
```

Expected:

```text
{
  error: null,
  address: '10.130.249.217',
  family: 4
}
```

Test hostname kedua:

```bash
node -e "require('dns').lookup('mail.xtcindonesia.id', (e,a,f)=>console.log({error:e,address:a,family:f}))"
```

Expected:

```text
{
  error: null,
  address: '10.130.249.217',
  family: 4
}
```

---

# 11. Test Koneksi SMTP

Setelah DNS berhasil, test port SMTP:

```bash
nc -v mail.ayosatu.id 587
```

Expected:

```text
220 mail.ayosatu.id ESMTP Postfix
```

Atau gunakan:

```bash
nc -zv mail.ayosatu.id 587
```

Expected:

```text
mail.ayosatu.id (10.130.249.217:587) open
```

---

# 12. Test STARTTLS

Karena SMTP menggunakan port `587` dengan STARTTLS:

```bash
openssl s_client \
  -connect mail.ayosatu.id:587 \
  -starttls smtp \
  -servername mail.ayosatu.id \
  -crlf
```

Pastikan certificate sesuai hostname.

Hostname:

```text
mail.ayosatu.id
```

harus terdapat pada SAN certificate Zimbra.

Target:

```text
Verify return code: 0
```

---

# 13. Konfigurasi Aplikasi

Setelah DNS override berhasil, aplikasi tidak perlu menggunakan private IP secara langsung.

Gunakan hostname:

```env
MAIL_HOST="mail.ayosatu.id"
MAIL_PORT="587"
MAIL_USERNAME="info@xtcindonesia.id"
MAIL_PASSWORD="********"
MAIL_ENCRYPTION="tls"
MAIL_FROM_ADDRESS="info@xtcindonesia.id"
MAIL_FROM_NAME="XTC Indonesia"
```

Keuntungan menggunakan hostname dibanding:

```env
MAIL_HOST="10.130.249.217"
```

adalah TLS certificate tetap dapat divalidasi berdasarkan hostname.

Flow-nya:

```text
MAIL_HOST
    |
    v
mail.ayosatu.id
    |
    | CoreDNS override
    v
10.130.249.217
    |
    v
Zimbra
```

---

# 14. Tidak Perlu `hostAliases`

Jika CoreDNS override sudah berhasil, konfigurasi:

```yaml
hostAliases:
  - ip: "10.130.249.217"
    hostnames:
      - "mail.xtcindonesia.id"
      - "mail.ayosatu.id"
```

sebenarnya sudah tidak diperlukan untuk kebutuhan DNS tersebut.

Sebaiknya pilih satu mekanisme agar konfigurasi tidak membingungkan.

Dengan CoreDNS override:

```text
Pod
 ↓
CoreDNS
 ↓
10.130.249.217
```

lebih terpusat dan konsisten untuk seluruh workload yang menggunakan cluster DNS.

---

# 15. Validasi Akhir

Gunakan checklist berikut:

```text
[ ] ConfigMap coredns-custom tersedia
[ ] mail.override sudah benar
[ ] CoreDNS berhasil restart
[ ] CoreDNS tidak mengalami error
[ ] nslookup mail.ayosatu.id → 10.130.249.217
[ ] nslookup mail.xtcindonesia.id → 10.130.249.217
[ ] Node.js dns.lookup() → 10.130.249.217
[ ] nc mail.ayosatu.id 587 berhasil
[ ] STARTTLS berhasil
[ ] Certificate hostname valid
[ ] Aplikasi berhasil melakukan SMTP authentication
[ ] Email berhasil terkirim
```

---

# 16. Troubleshooting

## DNS masih mengarah ke public IP

Cek:

```bash
nslookup mail.ayosatu.id
```

Jika masih:

```text
139.59.112.53
```

cek ConfigMap:

```bash
kubectl -n kube-system get configmap coredns-custom -o yaml
```

Kemudian restart:

```bash
kubectl -n kube-system rollout restart deployment coredns
```

---

## CoreDNS error setelah perubahan

Cek:

```bash
kubectl -n kube-system logs -l k8s-app=kube-dns --tail=200
```

Jika konfigurasi bermasalah, rollback dengan menghapus ConfigMap:

```bash
kubectl -n kube-system delete configmap coredns-custom
```

Kemudian restart:

```bash
kubectl -n kube-system rollout restart deployment coredns
```

---

## DNS benar tetapi SMTP timeout

Pastikan:

```bash
nc -zv mail.ayosatu.id 587
```

Kemudian cek routing/network dari node atau pod menuju:

```text
10.130.249.217:587
```

---

## SMTP mencapai server tetapi TLS gagal

Gunakan:

```bash
openssl s_client \
  -connect mail.ayosatu.id:587 \
  -starttls smtp \
  -servername mail.ayosatu.id \
  -crlf
```

Pastikan hostname SMTP yang digunakan terdapat pada certificate SAN.

Hindari menonaktifkan certificate verification sebagai solusi permanen.

---

# 17. File Final

Struktur konfigurasi yang digunakan:

```text
coredns-custom
└── mail.override
```

Isi:

```text
hosts {
  10.130.249.217 mail.ayosatu.id
  10.130.249.217 mail.xtcindonesia.id
  fallthrough
}
```

Dengan konfigurasi ini, DNS internal Kubernetes akan melakukan override:

```text
mail.ayosatu.id
        ↓
10.130.249.217

mail.xtcindonesia.id
        ↓
10.130.249.217
```

tanpa perlu mengubah DNS publik dan tanpa perlu mengubah source code aplikasi.