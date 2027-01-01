# Subscribe to alerts

Go to your ntfy domain and subscribe to the `alerts` topic.

- Username: (leave empty)
- Password: get it from the command below

```sh
cd infra/production
kubectl -n monitoring-system \
    get secret ntfy-auth \
    -o jsonpath='{.data.token}' \
    | base64 -d
```

There's a dead man's switch that fires an alert
if there's no heartbeat from Alertmanager for 15 minutes.
