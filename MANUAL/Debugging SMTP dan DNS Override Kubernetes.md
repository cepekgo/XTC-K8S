# Debugging SMTP & DNS Override Kubernetes

Panduan debugging koneksi SMTP dari aplikasi Node.js di dalam Kubernetes, khususnya ketika hostname SMTP harus diarahkan ke private IP melalui CoreDNS.

---

## 1. Masuk ke Pod Aplikasi

Masuk ke shell deployment:

```bash
kubectl exec -it -n xtc deployment/xtc-xtc-backend-app -- sh
```

Pastikan sudah berada di container:

```text
/app $
```

---

# 2. Cek DNS dengan `nslookup`

Test hostname SMTP:

```bash
nslookup mail.ayosatu.id
```

Test hostname kedua:

```bash
nslookup mail.xtcindonesia.id
```

### Kondisi bermasalah

Jika hasilnya:

```text
Name:    mail.ayosatu.id
Address: 139.59.112.53
```

berarti DNS masih mengarah ke **public IP**.

### Kondisi yang benar

```text
Name:    mail.ayosatu.id
Address: 10.130.249.217
```

dan:

```text
Name:    mail.xtcindonesia.id
Address: 10.130.249.217
```

Pastikan DNS server mengarah ke CoreDNS Kubernetes:

```text
Server:   10.108.128.10
```

---

# 3. Cek Resolver Node.js

`nslookup` saja belum cukup.

Karena aplikasi menggunakan Node.js/Nodemailer, lakukan test menggunakan resolver Node.js:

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

## Kenapa test ini penting?

Pada kasus tertentu, hasil:

```bash
nslookup mail.ayosatu.id
```

bisa berbeda dengan resolver yang digunakan aplikasi.

Karena itu validasi harus dilakukan pada level:

```text
CoreDNS
   ↓
nslookup
   ↓
Node.js DNS
   ↓
Nodemailer
```

---

# 4. Cek `/etc/resolv.conf`

Lihat DNS resolver yang digunakan container:

```bash
cat /etc/resolv.conf
```

Contoh:

```text
search xtc.svc.cluster.local svc.cluster.local cluster.local
nameserver 10.108.128.10
options ndots:5
```

Yang penting:

```text
nameserver 10.108.128.10
```

merupakan service DNS Kubernetes/CoreDNS.

---

# 5. Cek Resolusi dari `/etc/hosts`

Periksa:

```bash
cat /etc/hosts
```

Jika menggunakan `hostAliases`, hostname dapat muncul di sini.

Contoh:

```text
10.130.249.217 mail.xtcindonesia.id mail.ayosatu.id
```

Kemudian cek menggunakan:

```bash
getent hosts mail.ayosatu.id
```

atau:

```bash
getent ahostsv4 mail.ayosatu.id
```

Expected:

```text
10.130.249.217 mail.ayosatu.id
```

### Catatan

`/etc/hosts` dan CoreDNS merupakan mekanisme berbeda.

`hostAliases` dapat membuat:

```text
/etc/hosts
```

berisi private IP, tetapi query langsung ke CoreDNS masih dapat memberikan public IP.

---

# 6. Test Koneksi TCP SMTP

Setelah DNS benar, test port SMTP:

```bash
nc -zv mail.ayosatu.id 587
```

Expected:

```text
mail.ayosatu.id (10.130.249.217:587) open
```

Untuk melihat banner SMTP:

```bash
nc -v mail.ayosatu.id 587
```

Expected:

```text
220 mail.ayosatu.id ESMTP Postfix
```

Jika mendapatkan banner tersebut, berarti:

```text
DNS
  ↓
10.130.249.217
  ↓
TCP 587
  ↓
Postfix
```

sudah berhasil.

---

# 7. Test TCP Langsung ke Private IP

Untuk memastikan masalah bukan pada DNS:

```bash
nc -v 10.130.249.217 587
```

Expected:

```text
220 mail.ayosatu.id ESMTP Postfix
```

Jika direct IP berhasil tetapi hostname gagal, fokus debugging pada DNS.

---

# 8. Test STARTTLS dengan OpenSSL

SMTP port `587` menggunakan STARTTLS.

Gunakan:

```bash
openssl s_client \
  -connect mail.ayosatu.id:587 \
  -starttls smtp \
  -servername mail.ayosatu.id \
  -crlf
```

Parameter:

| Parameter | Fungsi |
|---|---|
| `-connect` | alamat dan port SMTP |
| `-starttls smtp` | melakukan SMTP STARTTLS |
| `-servername` | hostname untuk TLS SNI |
| `-crlf` | menggunakan CRLF untuk SMTP |

---

# 9. Validasi Certificate

Perhatikan bagian certificate:

```text
subject=CN = mail.ayosatu.id
```

dan SAN certificate.

Hostname:

```text
mail.ayosatu.id
```

harus terdapat di SAN certificate.

Target:

```text
Verify return code: 0 (ok)
```

Jika menggunakan:

```text
mail.ayosatu.id
```

sebagai `MAIL_HOST`, TLS dapat melakukan validasi berdasarkan hostname tersebut.

---

# 10. Jangan Gunakan Private IP sebagai `MAIL_HOST`

Hindari:

```env
MAIL_HOST="10.130.249.217"
```

jika certificate hanya diterbitkan untuk hostname.

Lebih baik:

```env
MAIL_HOST="mail.ayosatu.id"
```

dengan DNS internal:

```text
mail.ayosatu.id
        ↓
10.130.249.217
```

Dengan demikian:

```text
Network destination
    ↓
10.130.249.217

TLS hostname
    ↓
mail.ayosatu.id
```

tetap benar.

---

# 11. Test DNS Menggunakan Node.js

Gunakan:

```bash
node -e "require('dns').lookup('mail.ayosatu.id', (e,a,f)=>console.log({error:e,address:a,family:f}))"
```

Jika berhasil:

```text
{
  error: null,
  address: '10.130.249.217',
  family: 4
}
```

Jika mendapatkan:

```text
139.59.112.53
```

berarti aplikasi masih mendapatkan public IP.

---

# 12. Debug Nodemailer

Jika tersedia script test SMTP:

```bash
npm run mail:test -- alamat@email.com
```

Perhatikan hostname yang digunakan:

```text
Initialized MailService transporter with host: mail.ayosatu.id:587
```

Jika muncul:

```text
Connection timeout
```

jangan langsung menyimpulkan SMTP server bermasalah.

Lakukan urutan:

```text
nslookup
   ↓
Node.js dns.lookup()
   ↓
nc
   ↓
openssl
   ↓
Nodemailer
```

---

# 13. Mengaktifkan Debug Nodemailer

Untuk test langsung dengan Nodemailer, gunakan konfigurasi debug:

```javascript
const nodemailer = require('nodemailer');

const transporter = nodemailer.createTransport({
  host: 'mail.ayosatu.id',
  port: 587,
  secure: false,
  requireTLS: true,
  auth: {
    user: 'info@xtcindonesia.id',
    pass: 'PASSWORD',
  },
  tls: {
    servername: 'mail.ayosatu.id',
    rejectUnauthorized: true,
  },
  logger: true,
  debug: true,
});

transporter.verify((error, success) => {
  console.log({ error, success });
});
```

Perhatikan baris seperti:

```text
Resolved mail.ayosatu.id as 10.130.249.217
```

Yang **tidak diinginkan**:

```text
Resolved mail.ayosatu.id as 139.59.112.53
```

---

# 14. Interpretasi Error Nodemailer

## Connection timeout

Contoh:

```text
Connection timeout
```

Kemungkinan:

```text
DNS → public IP
```

atau:

```text
Network → port 587 blocked
```

atau:

```text
Firewall
```

Cek:

```bash
node -e "require('dns').lookup('mail.ayosatu.id', (e,a,f)=>console.log({error:e,address:a,family:f}))"

nc -zv mail.ayosatu.id 587
```

---

## `ECONNREFUSED`

Contoh:

```text
ECONNREFUSED
```

Berarti host dapat dijangkau tetapi port tidak menerima koneksi.

Cek:

```bash
nc -zv 10.130.249.217 587
```

---

## `ETIMEDOUT`

Biasanya koneksi tidak mendapatkan response dalam timeout.

Periksa:

```text
DNS
Network
Firewall
Routing
SMTP service
```

---

## `EAUTH`

Contoh:

```text
EAUTH
535 Authentication failed
```

Ini biasanya menunjukkan koneksi SMTP sudah berhasil, tetapi authentication gagal.

Periksa:

```env
MAIL_USERNAME
MAIL_PASSWORD
```

---

## `CERT_HAS_EXPIRED`

Certificate server sudah expired.

Periksa:

```bash
openssl s_client \
  -connect mail.ayosatu.id:587 \
  -starttls smtp \
  -servername mail.ayosatu.id
```

---

## `ERR_TLS_CERT_ALTNAME_INVALID`

Biasanya hostname yang digunakan tidak terdapat di certificate SAN.

Contoh yang bermasalah:

```text
connect ke:
10.130.249.217
```

sementara certificate hanya memiliki:

```text
mail.ayosatu.id
```

Gunakan:

```text
mail.ayosatu.id
```

sebagai hostname SMTP.

---

# 15. Debug CoreDNS

Cek ConfigMap:

```bash
kubectl -n kube-system get configmap coredns-custom -o yaml
```

Pastikan:

```yaml
data:
  mail.override: |
    hosts {
      10.130.249.217 mail.ayosatu.id
      10.130.249.217 mail.xtcindonesia.id
      fallthrough
    }
```

Cek CoreDNS Deployment:

```bash
kubectl -n kube-system get deployment coredns -o yaml
```

Pastikan terdapat:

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

---

# 16. Restart CoreDNS

Setelah perubahan konfigurasi:

```bash
kubectl -n kube-system rollout restart deployment coredns
```

Monitor:

```bash
kubectl -n kube-system rollout status deployment coredns
```

Cek pod:

```bash
kubectl -n kube-system get pods -l k8s-app=kube-dns
```

---

# 17. Cek Log CoreDNS

```bash
kubectl -n kube-system logs -l k8s-app=kube-dns --tail=100
```

Warning berikut:

```text
[WARNING] No files matching import glob pattern: custom/*.server
```

tidak masalah jika memang tidak menggunakan file `.server`.

Yang perlu diperhatikan adalah error seperti:

```text
Failed to load
Corefile
plugin/errors
```

atau error parsing konfigurasi.

---

# 18. Debugging Flow Lengkap

Gunakan urutan berikut:

```text
┌──────────────────────────────┐
│ 1. Masuk Pod                 │
│ kubectl exec                 │
└──────────────┬───────────────┘
               ↓
┌──────────────────────────────┐
│ 2. nslookup                  │
│ mail.ayosatu.id              │
└──────────────┬───────────────┘
               ↓
       10.130.249.217 ?
               │
          YES  │  NO
               │
               ↓
┌──────────────────────────────┐
│ 3. Node.js dns.lookup()      │
└──────────────┬───────────────┘
               ↓
       10.130.249.217 ?
               │
          YES  │  NO
               │
               ↓
┌──────────────────────────────┐
│ 4. nc :587                   │
└──────────────┬───────────────┘
               ↓
          Connected ?
               │
          YES  │  NO
               │
               ↓
┌──────────────────────────────┐
│ 5. openssl STARTTLS          │
└──────────────┬───────────────┘
               ↓
       Certificate valid ?
               │
          YES  │  NO
               │
               ↓
┌──────────────────────────────┐
│ 6. Nodemailer                │
│ npm run mail:test            │
└──────────────┬───────────────┘
               ↓
       SMTP Authentication
               │
               ↓
            SUCCESS
```

---

# 19. Quick Diagnostic Commands

Jika ingin melakukan pengecekan cepat dari pod:

```bash
nslookup mail.ayosatu.id

node -e "require('dns').lookup('mail.ayosatu.id', (e,a,f)=>console.log({error:e,address:a,family:f}))"

getent ahostsv4 mail.ayosatu.id

nc -zv mail.ayosatu.id 587

openssl s_client \
  -connect mail.ayosatu.id:587 \
  -starttls smtp \
  -servername mail.ayosatu.id \
  -crlf
```

Kemudian test aplikasi:

```bash
npm run mail:test -- alamat@email.com
```

---

# 20. Expected Final State

DNS:

```text
mail.ayosatu.id      → 10.130.249.217
mail.xtcindonesia.id → 10.130.249.217
```

SMTP:

```text
10.130.249.217:587 → OPEN
```

TLS:

```text
mail.ayosatu.id → Certificate SAN valid
```

Application:

```text
Nodemailer
    ↓
mail.ayosatu.id
    ↓
10.130.249.217:587
    ↓
STARTTLS
    ↓
SMTP AUTH
    ↓
Email sent
```

## Kesimpulan

Untuk kasus SMTP internal Kubernetes, debugging harus dilakukan secara berurutan:

```text
DNS
 ↓
Node.js DNS
 ↓
TCP
 ↓
SMTP
 ↓
STARTTLS
 ↓
Certificate
 ↓
Authentication
 ↓
Application
```

Jangan langsung melakukan perubahan pada aplikasi sebelum memastikan layer sebelumnya sudah berhasil.