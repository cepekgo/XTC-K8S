```
kubectl create secret generic dockerlogin \
  -n xtc \
  --from-file=.dockerconfigjson=SECRET/dockerconfig.json \
  --type=kubernetes.io/dockerconfigjson
```

```
kubectl create secret generic xtc-backend-env --from-file=.env=.env -n xtc --dry-run=client -o yaml | kubectl apply -f -
```

```
kubectl create secret generic xtc-web-env --from-file=.env=.env -n xtc --dry-run=client -o yaml | kubectl apply -f -
```